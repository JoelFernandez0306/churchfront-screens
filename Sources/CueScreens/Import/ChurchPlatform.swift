import Foundation

/// The church's own website (its service planning): a plan becomes the
/// playlist, the way the Planning Center import does. Songs match the
/// library by CCLI number, then by title, or are built from the website's
/// words (or its ChordPro chart) when the library lacks them. The week's key
/// becomes the song's playing key, and a song with no chords yet gets the
/// website's chart. An item with no slides anywhere is a placeholder, a spot to
/// fill, and only the plan's own headings are headers.
///
/// The website answers three requests, documented in the church platform
/// repository (apps/web/src/app/api/screens):
///
///     GET  <site>/api/screens/plans        upcoming services, soonest first
///     GET  <site>/api/screens/plans/<id>   one plan's items in order
///     POST <site>/api/screens/songs        the words of songs this library has;
///                                          the website keeps them only for songs without any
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

    static func get(_ path: String) async throws -> Any { try await send(path) }

    /// A GET, or a POST when there is a body to send.
    private static func send(_ path: String, body: Any? = nil) async throws -> Any {
        guard let site, let token else {
            throw Problem(message: "The church website isn't connected. Add its address and key in Settings, General, Church website.")
        }
        guard let url = URL(string: site + path) else { throw Problem(message: "Bad address \(site + path).") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("Innovation Screens", forHTTPHeaderField: "User-Agent")
        if let body {
            req.httpMethod = "POST"
            req.timeoutInterval = 60
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw Problem(message: "The church website didn't accept the key. Check it matches SCREENS_TOKEN on the website.") }
        if code == 404 { throw Problem(message: "The church website has no such plan, or is an older version that can't do this yet.") }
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
        var result = apply(plan)
        // The plan's songs this Mac has slides for: their words go to the website when it has none, so the
        // next Mac to make this playlist gets the slides too. The playlist is made either way.
        let lacking = songsToShare(plan)
        if !lacking.isEmpty, let shared = try? await share(lacking), shared.words > 0 {
            result.lines.append("The words of \(shared.words) \(shared.words == 1 ? "song" : "songs") were saved on the website.")
        }
        return result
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
        var empty: [String] = []
        for item in plan["items"] as? [[String: Any]] ?? [] {
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if let song = item["song"] as? [String: Any] {
                let (p, how) = songPresentation(song, fallbackTitle: title)
                if let p {
                    var it = PlaylistItem(kind: .presentation(p.id))
                    it.arrangementID = p.arrangementID
                    pl.items.append(it)
                } else if !title.isEmpty {
                    pl.items.append(PlaylistItem(kind: .placeholder(title)))
                }
                lines.append("\(title): \(how)")
            } else if item["kind"] as? String == "header" {
                if !title.isEmpty { pl.items.append(PlaylistItem(kind: .header(title))) }
            } else {
                // The message, announcements, prayer: the library's copy when there is one.
                let want = ChordCharts.loose(title)
                if !want.isEmpty, let p = store.presentations.first(where: { ChordCharts.loose($0.name) == want }) {
                    pl.items.append(PlaylistItem(kind: .presentation(p.id)))
                } else if !title.isEmpty {
                    pl.items.append(PlaylistItem(kind: .placeholder(title)))
                    if item["kind"] as? String == "song" { lines.append("\(title): no song picked on the website yet") } else { empty.append(title) }
                }
            }
        }
        if !empty.isEmpty { lines.append("No slides in the library, kept as spots to fill: " + empty.joined(separator: ", ")) }
        store.editShow { s in
            s.playlists.removeAll { $0.name == pl.name }
            s.playlists.append(pl)
        }
        UIState.shared.playlistID = pl.id
        return Result(playlist: pl.name, lines: lines)
    }

    // MARK: Sharing words

    struct Shared { var words: Int; var charts: Int; var missing: Int }

    /// The plan's songs the website has no words for and this library does.
    static func songsToShare(_ plan: [String: Any]) -> [[String: Any]] {
        (plan["items"] as? [[String: Any]] ?? []).compactMap { item in
            guard let song = item["song"] as? [String: Any], let title = song["title"] as? String,
                  (song["lyrics"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let found = librarySong(title: title, ccli: (song["ccliNumber"] as? String ?? "").filter(\.isNumber)), found.sure,
                  var row = words(of: found.song) else { return nil }
            // Under the website's own title and number, so they land on that very song.
            row["title"] = title
            row["ccliNumber"] = song["ccliNumber"] as? String ?? ""
            return row
        }
    }

    /// Every song in the library, for "Send song words".
    static func shareLibrary() async throws -> Shared {
        let songs = Store.shared.presentations.filter { $0.kind == .song || !$0.ccli.songNumber.isEmpty }.compactMap(words(of:))
        guard !songs.isEmpty else { throw Problem(message: "There are no songs with words in this library yet.") }
        var sum = Shared(words: 0, charts: 0, missing: 0)
        // In parts, so no request is larger than the website takes.
        for start in stride(from: 0, to: songs.count, by: 400) {
            let r = try await share(Array(songs[start..<min(start + 400, songs.count)]))
            sum.words += r.words; sum.charts += r.charts; sum.missing = r.missing
        }
        return sum
    }

    private static func share(_ songs: [[String: Any]]) async throws -> Shared {
        guard let r = try await send("/api/screens/songs", body: ["songs": songs]) as? [String: Any] else {
            throw Problem(message: "The church website sent something unexpected.")
        }
        return Shared(words: r["words"] as? Int ?? 0, charts: r["charts"] as? Int ?? 0, missing: r["missing"] as? Int ?? 0)
    }

    /// A song as the website takes it: its sections in the order they were written, each name in brackets on its own line
    /// and a blank line between slides, which `LyricParser` reads back to the same slides. Chords go along as
    /// ChordPro when the slides have them and the key they are written in is known. Nil for a song without words.
    static func words(of p: Presentation) -> [String: Any]? {
        var lyrics: [String] = [], chart: [String] = [], chords = false
        for g in p.groups {
            var slides: [String] = [], marked: [String] = []
            for s in g.slides {
                let text = tidy(s.plainText)
                if text.isEmpty { continue }
                slides.append(text)
                if let c = s.chords, c.contains("[") { chords = true; marked.append(tidy(c)) } else { marked.append(text) }
            }
            if slides.isEmpty { continue }
            let name = g.name.components(separatedBy: CharacterSet(charactersIn: "[]\n")).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            lyrics.append("[\(name.isEmpty ? "Verse" : name)]\n" + slides.joined(separator: "\n\n"))
            chart.append("{c: \(name.isEmpty ? "Verse" : name)}\n" + marked.joined(separator: "\n\n"))
        }
        guard !lyrics.isEmpty, !p.name.isEmpty else { return nil }
        var row: [String: Any] = ["title": String(p.name.prefix(200)), "ccliNumber": p.ccli.songNumber, "lyrics": lyrics.joined(separator: "\n\n")]
        if chords, let key = p.key, !key.isEmpty {
            row["chordChart"] = chart.joined(separator: "\n\n")
            row["chartKey"] = key
        }
        return row
    }

    /// One slide's lines, trimmed, without the empty ones: an empty line would start another slide.
    private static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: CharacterSet(charactersIn: "\n\r\u{2028}\u{2029}\u{0B}"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The library's song for one on the website: the same CCLI number, else the same title. Of several with
    /// that title, the one spelled the same comes first, then a song before other slides. One whose own CCLI number
    /// differs is still used, since a missing song is worse on Sunday than another version of it, and `sure` is false.
    static func librarySong(title: String, ccli: String) -> (song: Presentation, sure: Bool)? {
        let store = Store.shared
        let songs = store.presentations.filter { hasWords($0) }
        if !ccli.isEmpty, let p = songs.first(where: { $0.kind == .song && $0.ccli.songNumber == ccli }) { return (p, true) }
        let want = ChordCharts.loose(title)
        guard !want.isEmpty else { return nil }
        func agrees(_ p: Presentation) -> Bool { ccli.isEmpty || p.ccli.songNumber.isEmpty || p.ccli.songNumber == ccli }
        func rank(_ p: Presentation) -> Int {
            (agrees(p) ? 0 : 4) + (p.kind == .song ? 0 : 2) + (p.name.caseInsensitiveCompare(title) == .orderedSame ? 0 : 1)
        }
        guard let best = songs.filter({ ChordCharts.loose($0.name) == want }).min(by: { rank($0) < rank($1) }) else { return nil }
        return (best, agrees(best))
    }

    private static func hasWords(_ p: Presentation) -> Bool {
        p.groups.contains { $0.slides.contains { s in s.elements.contains { !($0.kind == .text && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } } }
    }

    /// The library's copy of a song, or one built from the website's words, or from its chart.
    private static func songPresentation(_ song: [String: Any], fallbackTitle: String) -> (Presentation?, String) {
        let store = Store.shared
        let name = (song["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        let ccli = (song["ccliNumber"] as? String ?? "").filter(\.isNumber)
        let chartText = song["chordChart"] as? String
        let chartKey = song["chartKey"] as? String
        func filled(_ s: String?) -> String? { s.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }
        var notes: [String] = []
        var p: Presentation
        // A song that is here but whose slides are all empty: filled in, not doubled.
        let blank = store.presentations.first { $0.kind == .song && !hasWords($0) && ChordCharts.loose($0.name) == ChordCharts.loose(name) }

        if let found = librarySong(title: name, ccli: ccli) {
            p = found.song
            notes.append(found.sure ? "in the library" : "in the library with another CCLI number, check it's the right version")
        } else if let words = filled(song["lyrics"] as? String) ?? filled(chartText) {
            let fromWords = filled(song["lyrics"] as? String) != nil
            var groups = fromWords ? LyricParser.parse(words) : TextImport.chordPro(words, fallbackTitle: name).groups
            // Headings with nothing under them, or a chart of chords only, are no slides.
            groups.removeAll { $0.slides.isEmpty }
            guard !groups.isEmpty else { return (nil, "not in the library, and there are no words for it on the website") }
            p = Presentation(name: name, kind: .song, groups: groups)
            if let blank {
                p = blank
                p.groups = groups
                p.arrangements = []
                p.arrangementID = nil
            }
            if let a = song["author"] as? String, !a.isEmpty { p.ccli.author = a }
            if !ccli.isEmpty { p.ccli.songNumber = ccli }
            if let c = song["copyright"] as? String, !c.isEmpty, p.ccli.publisher.isEmpty { p.ccli.publisher = c }
            notes.append(fromWords ? "slides made from the website's words" : "slides made from the website's chart")
        } else if let blank {
            p = blank
            notes.append("in the library, but its slides are empty")
        } else {
            return (nil, "no slides yet. It isn't in this Mac's library, and the website has no words for it")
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

/// The church website for the assistant: plans in, and words for songs that have none out; the connection itself stays the operator's.
@MainActor
enum ChurchPlatformTools {
    typealias Outcome = AssistantTools.Outcome

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "church_plan", "eager_input_streaming": true,
        "description": """
            The church's own website (its service planning). status says whether it's connected; plans lists the \
            upcoming services; import makes a plan (the next one unless plan is given) into a playlist: songs matched \
            to the library by CCLI number or title, or built from the website's words or ChordPro chart, each in that week's \
            key, with the website's chords on songs that have none. Items without slides are placeholders. Songs in the \
            library whose words the website lacks are saved there. Importing the same plan again replaces its playlist.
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
