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
/// the workspace), or a placeholder (field 8). Any other item that holds a file address is a picture, video
/// or sound put straight in the playlist. The other files in Playlists list ProPresenter's media bins.
enum ProPresenterPlaylists {
    enum Item {
        case header(String, RGBA?)
        case presentation(name: String, url: URL?, relative: String?)
        case placeholder(String)
        case media(MediaRef)
        case other(String)               // a kind of item this app doesn't read
    }

    struct Entry { var name: String; var items: [Item] }
    private struct Entries: @unchecked Sendable { var list: [Entry] }

    static func read(workspace: URL, missing: MissingMedia? = nil) -> [Entry] {
        let media = MediaResolver(presentationURL: nil, workspace: workspace, missing: missing)
        guard let data = try? Data(contentsOf: workspace.appendingPathComponent("Playlists/Library")) else { return [] }
        let root = PBMessage(data)
        var out: [Entry] = []
        func walk(_ node: PBMessage) {
            if let items = node.message(13) {
                out.append(Entry(name: node.string(2) ?? "Playlist", items: items.messages(1).map { item($0, media: media) }))
            }
            for child in node.message(12)?.messages(1) ?? [] { walk(child) }
        }
        if let library = root.message(3) { walk(library) }
        return out
    }

    /// The pictures, videos and sounds in ProPresenter's own media bins, wherever on this Mac they are.
    static func binMedia(workspace: URL) -> [MediaRef] {
        let folder = workspace.appendingPathComponent("Playlists")
        let media = MediaResolver(presentationURL: nil, workspace: workspace)
        var seen = Set<String>()
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { $0.lastPathComponent != "Library" }
            .compactMap { try? Data(contentsOf: $0) }
            .flatMap { PBMessage($0).fileURLs() }
            .compactMap(media.resolve(url:))
            .filter { seen.insert($0.path).inserted }
    }

    private static func item(_ m: PBMessage, media: MediaResolver) -> Item {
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
        for u in m.fileURLs() { if let ref = media.resolve(url: u) { return .media(ref) } }
        return .other(name)
    }

    /// The workspace ProPresenter has open (its own setting), else the one used last. A Mac that has had
    /// ProPresenter for years can hold an old one in one place and the one in use in another.
    static var activeWorkspace: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let s = CFPreferencesCopyAppValue("applicationShowDirectory" as CFString, "com.renewedvision.propresenter" as CFString) as? String {
            let u = URL(fileURLWithPath: (s as NSString).expandingTildeInPath)
            if FileManager.default.fileExists(atPath: u.appendingPathComponent("Libraries").path) { return u }
        }
        let all = workspaces()
        return all.max { lastUsed($0) < lastUsed($1) } ?? standardPlaces[0]
    }

    /// Where ProPresenter 7 keeps a workspace unless told otherwise.
    private static var standardPlaces: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Library/Application Support/RenewedVision/ProPresenter/UserWorkspaces/ProPresenter"),
                home.appendingPathComponent("Documents/ProPresenter")]
    }

    /// Every standard place on this Mac that holds a library.
    static func workspaces() -> [URL] {
        standardPlaces.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Libraries").path) }
    }

    /// When a workspace last changed: its playlists or its library folders.
    static func lastUsed(_ workspace: URL) -> Date {
        let fm = FileManager.default
        let libraries = workspace.appendingPathComponent("Libraries")
        let places = [libraries, workspace.appendingPathComponent("Playlists/Library")]
            + ((try? fm.contentsOfDirectory(at: libraries, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
        return places.compactMap { (try? fm.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }.max() ?? .distantPast
    }

    /// The folders ProPresenter's own copies of media are in. Its media can stay in Documents when its library
    /// is somewhere else, so for the ProPresenter on this Mac every standard place is looked in.
    static func mediaFolders(for workspace: URL, here: Bool) -> [URL] {
        var seen = Set<String>()
        return ([workspace] + (here ? standardPlaces : [])).map { $0.appendingPathComponent("Media") }
            .filter { FileManager.default.fileExists(atPath: $0.path) && seen.insert(key($0)).inserted }
    }

    static func isWorkspace(_ url: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: url.appendingPathComponent("Libraries").path)
            && fm.fileExists(atPath: url.appendingPathComponent("Playlists/Library").path)
    }

    /// A playlist brought in, with what each of its presentations was called in ProPresenter.
    struct Made { var id: UUID; var name: String; var items: [(name: String, itemID: UUID, presentation: UUID)] }
    struct Imported {
        var made: [Made] = [], lines: [String] = [], kept = 0, problems: [String] = []
        var filled: [String] = []            // playlists already here that were missing something
        var mediaCopied = 0
        var seen: [String: [String]] = [:]   // what each playlist had, for `ProPresenterUpdate.Record`
    }

    /// How a presentation file is looked up in `known`: accents and capitals never tell two files apart.
    static func key(_ url: URL) -> String {
        url.resolvingSymlinksInPath().path.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Brings a workspace's playlists in. Each presentation is found by its
    /// file: the one `known` says that file became, imported from the workspace when the library doesn't
    /// have it, or the library's copy of the same name. A playlist that was already here by name keeps its own
    /// order and gets only the songs and media it lacks (`fill`; `seen` is what the last import found in each).
    /// Two in ProPresenter with one name (in different folders) both come in, the second numbered, the same way
    /// every time. Headers keep their colors; placeholders come over as placeholders. With `copyMedia`, media
    /// in a playlist is copied into this library.
    @MainActor
    static func importPlaylists(workspace: URL, known: [String: UUID] = [:], fill: Bool = false, copyMedia: Bool = false,
                                seen: [String: [String]] = [:]) async -> Imported {
        let store = Store.shared
        var out = Imported()
        var made: [Playlist] = []
        var better: [UUID: [PlaylistItem]] = [:]
        let before = Dictionary(store.show.playlists.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var taken = Set<String>()
        let mediaDir = store.mediaDir
        let (entries, copied, lost) = await Task.detached(priority: .userInitiated) { () -> (Entries, Int, [String]) in
            let lost = MissingMedia()
            var list = read(workspace: workspace, missing: lost)
            let copier = copyMedia ? MediaCopier(into: mediaDir) : nil
            for e in list.indices {
                for i in list[e].items.indices {
                    if case .media(var m) = list[e].items[i], let copy = copier?.copy(m.path) { m.path = copy; list[e].items[i] = .media(m) }
                }
            }
            return (Entries(list: list), copier?.copied.count ?? 0, Set(lost.paths + lost.unsupported).sorted())
        }.value
        out.mediaCopied = copied
        out.problems += lost.map { "\(($0 as NSString).lastPathComponent), in a playlist, was not found on this Mac or is a kind of file this app can't show." }
        for entry in entries.list {
            var pl = Playlist(name: LibraryBundle.unique(entry.name, taken: taken))
            taken.insert(pl.name.lowercased())
            let old = before[pl.name.lowercased()]
            if old != nil && !fill {
                out.kept += 1
                out.lines.append("Playlist \(pl.name): already here, left alone"); continue
            }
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
                case .media(let m):
                    pl.items.append(PlaylistItem(kind: .media(m)))
                case .other:
                    others += 1
                }
            }
            let name = pl.name.lowercased(), keys = pl.items.compactMap(ProPresenterUpdate.key)
            if let old {
                out.kept += 1
                // Only the same playlist is filled in: one the last import knew, an empty one, or one that shares a song.
                let mine = Set(old.items.compactMap(ProPresenterUpdate.key))
                guard seen[name] != nil || old.items.isEmpty || !mine.isDisjoint(with: keys) else { continue }
                let r = old.items.isEmpty && seen[name] == nil ? (items: pl.items, added: pl.items.count)
                    : ProPresenterUpdate.missing(from: old.items, in: pl.items, seen: seen[name].map(Set.init))
                out.seen[name] = keys
                if r.added > 0 {
                    better[old.id] = r.items
                    out.filled.append("\(pl.name) (\(r.added))")
                }
                if !missing.isEmpty { out.problems.append("Playlist \(pl.name): not found: \(missing.joined(separator: ", "))") }
                continue
            }
            out.seen[name] = keys
            made.append(pl)
            out.made.append(record)
            let count = record.items.count
            let media = pl.items.filter { if case .media = $0.kind { return true } else { return false } }.count
            let holders = pl.items.filter { if case .placeholder = $0.kind { return true } else { return false } }.count
            var line = "Playlist \(pl.name): \(count) presentations, \(pl.items.count - count - holders - media) headers, \(holders) placeholders"
            if media > 0 { line += ", \(media) media" }
            var wrong: [String] = []
            if !missing.isEmpty { wrong.append("not found: \(missing.joined(separator: ", "))") }
            if others > 0 { wrong.append("\(others) other item\(others == 1 ? "" : "s") left out (a kind this app doesn't read)") }
            if !wrong.isEmpty {
                line += "; " + wrong.joined(separator: "; ")
                out.problems.append("Playlist \(pl.name): " + wrong.joined(separator: "; "))
            }
            out.lines.append(line)
        }
        if !made.isEmpty || !better.isEmpty {
            store.editShow { show in
                for i in show.playlists.indices { if let items = better[show.playlists[i].id] { show.playlists[i].items = items } }
                show.playlists += made
            }
        }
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
