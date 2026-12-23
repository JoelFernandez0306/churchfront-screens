import Foundation

/// ProPresenter 7's playlists, read straight from a workspace's
/// Playlists/Library file, so ProPresenter needn't be open with its
/// network API on (`ProPresenterLive` reads them that way). The file is only
/// read, never changed.
///
/// Its layout, as found in ProPresenter 7.x: the root's field 3 is the
/// library folder; a folder's field 12 holds its children (repeated field 1);
/// a playlist's field 13 holds its items (repeated field 1). An item has its
/// name in field 2 and is a header (field 3, color in 3.1 as four floats), a
/// presentation (field 4: 4.1.1 the file URL, 4.1.4.2 the path relative to
/// the workspace), or a placeholder (field 8).
enum ProPresenterPlaylists {
    enum Item {
        case header(String, RGBA?)
        case presentation(name: String, url: URL?, relative: String?)
        case placeholder(String)
        case other(String)               // a kind of item this app doesn't read
    }

    struct Entry { var name: String; var items: [Item] }

    static func read(workspace: URL) -> [Entry] {
        guard let data = try? Data(contentsOf: workspace.appendingPathComponent("Playlists/Library")) else { return [] }
        let root = PBMessage(data)
        var out: [Entry] = []
        func walk(_ node: PBMessage) {
            if let items = node.message(13) {
                out.append(Entry(name: node.string(2) ?? "Playlist", items: items.messages(1).compactMap(item)))
            }
            for child in node.message(12)?.messages(1) ?? [] { walk(child) }
        }
        if let library = root.message(3) { walk(library) }
        return out
    }

    private static func item(_ m: PBMessage) -> Item? {
        let name = m.string(2) ?? ""
        if let h = m.message(3) {
            let c = h.message(1)
            let color = c.map { RGBA(r: $0.double(1) ?? 1, g: $0.double(2) ?? 1, b: $0.double(3) ?? 1, a: $0.double(4) ?? 1) }
            return .header(name, color)
        }
        if let p = m.message(4) {
            let ref = p.message(1)
            let url = ref?.string(1).flatMap(URL.init(string:))
            return .presentation(name: name, url: url, relative: ref?.message(4)?.string(2))
        }
        if m.has(8) { return .placeholder(name) }
        return .other(name)
    }

    /// The workspace ProPresenter has open (its own setting), else the
    /// one named ProPresenter, as on a fresh install.
    static var activeWorkspace: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let s = CFPreferencesCopyAppValue("applicationShowDirectory" as CFString, "com.renewedvision.propresenter" as CFString) as? String {
            let u = URL(fileURLWithPath: (s as NSString).expandingTildeInPath)
            if FileManager.default.fileExists(atPath: u.appendingPathComponent("Libraries").path) { return u }
        }
        let support = home.appendingPathComponent("Library/Application Support/RenewedVision/ProPresenter/UserWorkspaces/ProPresenter")
        let documents = home.appendingPathComponent("Documents/ProPresenter")
        let fm = FileManager.default
        if !fm.fileExists(atPath: support.appendingPathComponent("Libraries").path),
           fm.fileExists(atPath: documents.appendingPathComponent("Libraries").path) { return documents }
        return support
    }

    static func isWorkspace(_ url: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: url.appendingPathComponent("Libraries").path)
            && fm.fileExists(atPath: url.appendingPathComponent("Playlists/Library").path)
    }

    /// A playlist brought in, with what each of its presentations was called in ProPresenter.
    struct Made { var id: UUID; var name: String; var items: [(name: String, itemID: UUID, presentation: UUID)] }
    struct Imported { var made: [Made] = []; var lines: [String] = []; var kept = 0; var problems: [String] = [] }

    /// How a presentation file is looked up in `known`: accents and capitals never tell two files apart.
    static func key(_ url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Brings a workspace's playlists in. Each presentation is found by its
    /// file: the one `known` says that file became, imported from the workspace when the library doesn't
    /// have it, or the library's copy of the same name. A playlist that was already here by name is
    /// left alone; two in ProPresenter with one name (in different folders) both come in, the second
    /// numbered. Headers keep their colors; placeholders come over as placeholders.
    @MainActor
    static func importPlaylists(workspace: URL, known: [String: UUID] = [:]) async -> Imported {
        let store = Store.shared
        var out = Imported()
        var made: [Playlist] = []
        let before = Set(store.show.playlists.map { $0.name.lowercased() })
        var taken = before
        for entry in read(workspace: workspace) {
            guard !before.contains(entry.name.lowercased()) else {
                out.kept += 1
                out.lines.append("Playlist \(entry.name): already here, left alone"); continue
            }
            var pl = Playlist(name: LibraryBundle.unique(entry.name, taken: taken))
            taken.insert(pl.name.lowercased())
            var record = Made(id: pl.id, name: entry.name, items: [])
            var missing: [String] = []
            var others = 0
            for item in entry.items {
                switch item {
                case .header(let name, let color):
                    var h = PlaylistItem(kind: .header(name))
                    h.color = color
                    pl.items.append(h)
                case .presentation(let name, let url, let relative):
                    guard let p = await presentation(name: name, url: url, relative: relative, workspace: workspace, known: known) else {
                        missing.append(name); continue
                    }
                    let it = PlaylistItem(kind: .presentation(p.id))
                    record.items.append((name, it.id, p.id))
                    pl.items.append(it)
                case .placeholder(let name):
                    pl.items.append(PlaylistItem(kind: .placeholder(name)))
                case .other:
                    others += 1
                }
            }
            made.append(pl)
            out.made.append(record)
            let count = record.items.count
            let holders = pl.items.filter { if case .placeholder = $0.kind { return true } else { return false } }.count
            var line = "Playlist \(pl.name): \(count) presentations, \(pl.items.count - count - holders) headers, \(holders) placeholders"
            var wrong: [String] = []
            if !missing.isEmpty { wrong.append("not found: \(missing.joined(separator: ", "))") }
            if others > 0 { wrong.append("\(others) other item\(others == 1 ? "" : "s") left out (media or a kind this app doesn't read)") }
            if !wrong.isEmpty {
                line += "; " + wrong.joined(separator: "; ")
                out.problems.append("Playlist \(pl.name): " + wrong.joined(separator: "; "))
            }
            out.lines.append(line)
        }
        if !made.isEmpty { store.editShow { $0.playlists += made } }
        return out
    }

    @MainActor
    private static func presentation(name: String, url: URL?, relative: String?, workspace: URL, known: [String: UUID]) async -> Presentation? {
        let store = Store.shared
        let fm = FileManager.default
        // The file in this workspace first (its relative path), then where the URL says, then the same
        // place under this workspace's Libraries (a workspace copied from another Mac).
        var places = [relative.map { workspace.appendingPathComponent($0) }, url].compactMap { $0 }
        if let parts = url?.pathComponents, let i = parts.lastIndex(of: "Libraries") {
            places.append(workspace.appendingPathComponent(parts[i...].joined(separator: "/")))
        }
        for f in places { if let id = known[key(f)], let p = store.presentation(id) { return p } }
        let files = places.filter { fm.fileExists(atPath: $0.path) }
        let title = files.first.map { ProPresenterImport.cleanTitle($0.deletingPathExtension().lastPathComponent) } ?? name
        if let p = store.presentations.first(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) { return p }
        if let f = files.first {
            _ = await Importer.run([f])
            if let p = store.presentations.first(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) { return p }
        }
        return store.presentations.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
    }
}
