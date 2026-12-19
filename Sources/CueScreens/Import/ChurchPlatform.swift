import Foundation

/// The church's own website (its service planning): a plan becomes the
/// playlist, the way the Planning Center import does. Songs match the
/// library by CCLI number, then by title, or are built from the website's
/// ChordPro chart when the library lacks them. The week's key becomes the
/// song's playing key, and a song with no chords yet gets the website's chart.
///
/// The website answers two read-only requests, documented in the church
/// platform repository (apps/web/src/app/api/screens):
///
///     GET <site>/api/screens/plans        upcoming services, soonest first
///     GET <site>/api/screens/plans/<id>   one plan's items in order
///
/// Both need "Authorization: Bearer <key>", the SCREENS_TOKEN the website is
/// set up with. The site address and key are entered by the operator in
/// Settings and kept in the keychain; nothing here can change them.
@MainActor
enum ChurchPlatform {
    static let siteKey = "churchplatform.site"
    static let tokenKey = "churchplatform.token"

    struct Problem: LocalizedError { var message: String; var errorDescription: String? { message } }

    /// The operator's site address. Debug builds can point at a stand-in server instead
    /// (CUESCREENS_CHURCH_BASE and CUESCREENS_CHURCH_TOKEN), so tests never touch the keychain.
    static var site: String? {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["CUESCREENS_CHURCH_BASE"], !s.isEmpty { return s }
        #endif
        return Keychain.get(siteKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    static var token: String? {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["CUESCREENS_CHURCH_TOKEN"], !s.isEmpty { return s }
        #endif
        return Keychain.get(tokenKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    static var connected: Bool { site != nil && token != nil }

    /// Saves the address as "https://host" (no path, no trailing slash). Only https is
    /// accepted, so the key never crosses the network in the clear.
    static func save(site raw: String, token: String) throws {
        guard let site = normalizedSite(raw) else { throw Problem(message: "The website address must start with https://.") }
        Keychain.set(siteKey, site)
        Keychain.set(tokenKey, token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// "church.example/team" to "https://church.example"; nil for anything but https.
    nonisolated static func normalizedSite(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), u.scheme?.lowercased() == "https", let host = u.host, !host.isEmpty else { return nil }
        return "https://\(host)" + (u.port.map { ":\($0)" } ?? "")
    }

    static func disconnect() {
        Keychain.set(siteKey, "")
        Keychain.set(tokenKey, "")
    }

    // MARK: HTTP

    static func get(_ path: String) async throws -> Any {
        guard let site, let token else {
            throw Problem(message: "The church website isn't connected. Add its address and key in Settings, General, Church website.")
        }
        guard let url = URL(string: site + path) else { throw Problem(message: "Bad address \(site + path).") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("Churchfront Screens", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw Problem(message: "The church website didn't accept the key. Check it matches SCREENS_TOKEN on the website.") }
        if code == 404 { throw Problem(message: "The church website has no such plan, or is an older version without the slides API.") }
        guard (200..<300).contains(code), let obj = try? JSONSerialization.jsonObject(with: data) else {
            throw Problem(message: "The church website answered \(code).")
        }
        return obj
    }

    // MARK: Reading

    struct Plan: Identifiable { var id: String; var name: String; var date: Date?; var label: String }

    static func plans() async throws -> [Plan] {
        guard let rows = try await get("/api/screens/plans") as? [[String: Any]] else {
            throw Problem(message: "The church website sent something other than a list of plans.")
        }
        return rows.compactMap { r in
            guard let id = r["id"] as? String else { return nil }
            let name = r["name"] as? String ?? "Service"
            let date = (r["startsAt"] as? String).flatMap(parseDate)
            return Plan(id: id, name: name, date: date, label: label(name: name, date: date))
        }
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func label(name: String, date: Date?) -> String {
        guard let date else { return name }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return name + " · " + f.string(from: date)
    }

    // MARK: Importing

    struct Result { var playlist: String; var lines: [String] }

    /// The plan (by id, or the next one) as a playlist. A playlist already
    /// made from this plan is replaced, so pulling again after the worship
    /// leader edits the plan keeps one copy.
    static func importPlan(_ planID: String?) async throws -> Result {
        let id: String
        if let planID, !planID.isEmpty {
            id = planID
        } else {
            guard let next = try await plans().first else { throw Problem(message: "The church website has no upcoming services.") }
            id = next.id
        }
        guard let plan = try await get("/api/screens/plans/\(id)") as? [String: Any] else {
            throw Problem(message: "The church website sent something other than a plan.")
        }
        return apply(plan)
    }

    /// A plan as the website sends it, made into the playlist. Separate from the request so
    /// self-tests can run it on a stand-in plan.
    @discardableResult
    static func apply(_ plan: [String: Any]) -> Result {
        let store = Store.shared
        let name = plan["name"] as? String ?? "Service"
        let date = (plan["startsAt"] as? String).flatMap(parseDate)
        var pl = Playlist(name: label(name: name, date: date), date: date)
        var lines: [String] = []
        for item in plan["items"] as? [[String: Any]] ?? [] {
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if let song = item["song"] as? [String: Any] {
                let (p, how) = songPresentation(song, fallbackTitle: title)
                if let p {
                    var it = PlaylistItem(kind: .presentation(p.id))
                    it.arrangementID = p.arrangementID
                    pl.items.append(it)
                } else if !title.isEmpty {
                    pl.items.append(PlaylistItem(kind: .header(title)))
                }
                lines.append("\(title): \(how)")
            } else {
                // The message, announcements, prayer: the library's copy when there is one.
                let want = ChordCharts.loose(title)
                if !want.isEmpty, let p = store.presentations.first(where: { ChordCharts.loose($0.name) == want }) {
                    pl.items.append(PlaylistItem(kind: .presentation(p.id)))
                } else if !title.isEmpty {
                    pl.items.append(PlaylistItem(kind: .header(title)))
                }
            }
        }
        store.editShow { s in
            s.playlists.removeAll { $0.name == pl.name }
            s.playlists.append(pl)
        }
        UIState.shared.playlistID = pl.id
        return Result(playlist: pl.name, lines: lines)
    }

    /// The library's copy of a song, or one built from the website's chart.
    private static func songPresentation(_ song: [String: Any], fallbackTitle: String) -> (Presentation?, String) {
        let store = Store.shared
        let name = (song["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        let ccli = (song["ccliNumber"] as? String ?? "").filter(\.isNumber)
        let chartText = song["chordChart"] as? String
        let chartKey = song["chartKey"] as? String
        let want = ChordCharts.loose(name)
        var notes: [String] = []
        var p: Presentation

        if !ccli.isEmpty, let found = store.presentations.first(where: { $0.kind == .song && $0.ccli.songNumber == ccli }) {
            p = found
            notes.append("in the library")
        } else if let found = store.presentations.first(where: { ChordCharts.loose($0.name) == want }) {
            p = found
            notes.append("in the library")
        } else if let chartText, !chartText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            p = TextImport.chordPro(chartText, fallbackTitle: name)
            p.name = name
            if let a = song["author"] as? String, !a.isEmpty { p.ccli.author = a }
            if !ccli.isEmpty { p.ccli.songNumber = ccli }
            if let c = song["copyright"] as? String, !c.isEmpty, p.ccli.publisher.isEmpty { p.ccli.publisher = c }
            guard !p.groups.isEmpty else { return (nil, "not in the library, and its chart on the website has no words") }
            notes.append("built from the website's chart")
        } else {
            return (nil, "not in the library, and the website has no chart for it. Import it from ProPresenter or its MultiTracks download")
        }

        // Chords: the website's chart, when the song has none yet.
        if !p.groups.contains(where: { $0.slides.contains { $0.chords != nil } }),
           let chartText, chartText.contains("[") {
            var c = ChordChart.parse(chartText)
            if c.key == nil, let k = chartKey, !k.isEmpty { c.key = k }
            let r = ChordChart.attach(c, to: p)
            if r.matched > 0 {
                p = r.presentation
                notes.append("chords on \(r.matched) of \(r.total) lines")
                if r.total > 0, Double(r.matched) / Double(r.total) < 0.67 {
                    notes.append("the slides' words and the website's chart differ, check before Sunday")
                }
            }
        }
        if let k = (song["key"] as? String)?.trimmingCharacters(in: .whitespaces), !k.isEmpty,
           Transpose.pitch(k.replacingOccurrences(of: "m", with: "")) != nil {
            p.playKey = k
            notes.append("plays in \(k)")
        }
        store.update(p)
        return (p, notes.joined(separator: ", "))
    }
}

/// The church website for the assistant: read-only, and the connection itself stays the operator's.
@MainActor
enum ChurchPlatformTools {
    typealias Outcome = AssistantTools.Outcome

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "church_plan", "eager_input_streaming": true,
        "description": """
            The church's own website (its service planning). status says whether it's connected; plans lists the \
            upcoming services; import makes a plan (the next one unless plan is given) into a playlist: songs matched \
            to the library by CCLI number or title, or built from the website's ChordPro chart, each in that week's \
            key, with the website's chords on songs that have none. Importing the same plan again replaces its playlist.
            """,
        "input_schema": ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["status", "plans", "import"]],
            "plan": ["type": "string", "description": "Plan id from plans; the next plan if omitted"],
        ], "required": ["action"]],
    ]]

    static func run(_ input: [String: Any]) async throws -> Outcome {
        switch input["action"] as? String ?? "status" {
        case "plans":
            let plans = try await ChurchPlatform.plans()
            if plans.isEmpty { return Outcome(text: "No upcoming services on the church website.") }
            return Outcome(text: plans.map { "\($0.label) (id \($0.id))" }.joined(separator: "\n"))
        case "import":
            let r = try await ChurchPlatform.importPlan(input["plan"] as? String)
            return Outcome(text: "Made the playlist \(r.playlist).\n" + r.lines.joined(separator: "\n"), summary: "Church website: \(r.playlist)")
        default:
            return Outcome(text: ChurchPlatform.connected
                ? "The church website is connected."
                : "The church website isn't connected. The operator adds its address and key in Settings, General, Church website.")
        }
    }
}
