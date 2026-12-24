import Foundation
import Observation

/// Moving a whole ProPresenter library here in one step: every presentation in every library, the
/// playlists, the props (as overlays), and the pictures, videos and sounds, copied into this library so nothing depends on
/// ProPresenter afterwards. With ProPresenter open on this Mac, its timers, messages and each
/// playlist's arrangements come too, through its published network API. ProPresenter is only read, never changed.
/// Running it again adds only what is new.
@MainActor
@Observable
final class ProPresenterLibrary {
    static let shared = ProPresenterLibrary()

    /// Where a library is: the folder that holds everything, and the folder with the presentations.
    struct Source: Sendable, Equatable { var workspace: URL; var libraries: URL }

    struct Report { var lines: [String] = []; var check: [String] = [] }

    /// Kept here rather than in the sheet, so closing the sheet neither stops an import nor loses its report.
    private(set) var working = false
    private(set) var progress = ""
    private(set) var report: Report?

    // MARK: Finding it

    /// The library ProPresenter uses on this Mac, when there is one.
    static var here: Source? {
        let w = ProPresenterPlaylists.activeWorkspace
        let l = w.appendingPathComponent("Libraries")
        return FileManager.default.fileExists(atPath: l.path) ? Source(workspace: w, libraries: l) : nil
    }

    /// The library in a folder someone picked: a ProPresenter folder, its Libraries folder, a folder holding
    /// one ProPresenter folder (a USB drive), or any folder of presentation files.
    nonisolated static func source(in picked: URL) -> Source? {
        let fm = FileManager.default
        func holds(_ u: URL) -> Bool { fm.fileExists(atPath: u.appendingPathComponent("Libraries").path) }
        if picked.lastPathComponent == "Libraries" { return Source(workspace: picked.deletingLastPathComponent(), libraries: picked) }
        if holds(picked) { return Source(workspace: picked, libraries: picked.appendingPathComponent("Libraries")) }
        let inside = ((try? fm.contentsOfDirectory(at: picked, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter(holds)
        if inside.count == 1 { return Source(workspace: inside[0], libraries: inside[0].appendingPathComponent("Libraries")) }
        return ProPresenterImport.files(under: picked).isEmpty ? nil : Source(workspace: picked, libraries: picked)
    }

    // MARK: Naming

    /// Decides what each incoming presentation is called. One already here by name is left alone. Two files
    /// with one name (the same song in two libraries) are one presentation when they say the same thing, and
    /// otherwise the second is named for its library. The same files always get the same names, so a second
    /// import finds everything the first one added.
    struct Namer {
        enum Place: Equatable { case add(String), here(UUID), same(UUID) }
        let existing: [String: UUID]                                       // lower case name -> its id
        private var placed: [String: (content: Int, id: UUID)] = [:]

        init(existing: [String: UUID]) { self.existing = existing }

        mutating func place(_ p: Presentation, library: String) -> Place {
            let content = Self.content(p)
            var n = 0
            while true {
                let name = n == 0 ? p.name : (n == 1 ? "\(p.name) (\(library))" : "\(p.name) (\(library)) \(n)")
                n += 1
                let key = name.lowercased()
                if let other = placed[key] {
                    if other.content == content { return .same(other.id) }
                    continue
                }
                if let id = existing[key] { placed[key] = (content, id); return .here(id) }
                placed[key] = (content, p.id)
                return .add(name)
            }
        }

        /// What a presentation says and shows, whatever its ids and dates.
        static func content(_ p: Presentation) -> Int {
            var h = Hasher()
            for g in p.groups {
                h.combine(g.name)
                for s in g.slides {
                    h.combine(s.label); h.combine(s.notes); h.combine(s.media?.path)
                    for e in s.elements { h.combine(e.text) }
                }
            }
            for a in p.arrangements {
                h.combine(a.name)
                for id in a.groupIDs { h.combine(p.groups.firstIndex { $0.id == id }) }
            }
            return h.finalize()
        }
    }

    // MARK: Presentations and media

    struct Songs {
        var added: [String] = [], skipped: [String] = [], failed: [String] = [], notes: [String] = []
        var same = 0                         // files that repeat one already brought in
        var known: [String: UUID] = [:]      // file (ProPresenterPlaylists.key) -> the presentation it became
        var mediaCopied = 0
    }

    private struct Loaded: @unchecked Sendable {
        var songs = Songs()
        var new: [Presentation] = []
        var bin: [MediaRef] = []
    }

    /// Reads every presentation and adds the new ones. With `copyMedia`, the files their slides show are copied
    /// into this library; with `mediaFolder` too, so is everything in ProPresenter's own Media folder, and all of
    /// it is added to the media bin.
    static func importSongs(from source: Source, copyMedia: Bool = false, mediaFolder: Bool = false,
                            progress: @escaping @Sendable (String) -> Void = { _ in }) async -> Songs {
        let store = Store.shared
        let existing = Dictionary(store.presentations.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a })
        let mediaDir = store.mediaDir
        let loaded = await Task.detached(priority: .userInitiated) {
            load(source, existing: existing, mediaDir: mediaDir, copyMedia: copyMedia, mediaFolder: mediaFolder, progress: progress)
        }.value
        progress("Adding \(loaded.new.count) presentations")
        store.withoutUndo {
            store.add(loaded.new)
            let have = Set(store.show.media.map(\.path))
            let bin = loaded.bin.filter { !have.contains($0.path) }
            if !bin.isEmpty { store.editShow { $0.media += bin } }
        }
        return loaded.songs
    }

    nonisolated private static func load(_ source: Source, existing: [String: UUID], mediaDir: URL, copyMedia: Bool, mediaFolder: Bool,
                                         progress: @Sendable (String) -> Void) -> Loaded {
        var out = Loaded()
        var namer = Namer(existing: existing)
        let copier = copyMedia ? MediaCopier(into: mediaDir) : nil
        var missing: [String: [String]] = [:]                              // media path -> presentations that use it
        let files = ProPresenterImport.files(under: source.libraries)
        for (i, file) in files.enumerated() {
            if i % 10 == 0 { progress("Reading presentation \(i + 1) of \(files.count)") }
            autoreleasepool {
                let lost = MissingMedia()
                do {
                    var p = file.pathExtension.lowercased() == "pro"
                        ? try ProPresenterImport.presentation(from: file, workspace: source.workspace, missing: lost)
                        : try ProPresenter6Import.presentation(from: file)
                    p.id = UUID()
                    let original = p.name
                    let library = libraryName(of: file, in: source.libraries)
                    switch namer.place(p, library: library) {
                    case .here(let id):
                        out.songs.skipped.append(p.name)
                        out.songs.known[ProPresenterPlaylists.key(file)] = id
                    case .same(let id):
                        out.songs.same += 1
                        out.songs.known[ProPresenterPlaylists.key(file)] = id
                    case .add(let name):
                        p.name = name
                        if name != original { out.songs.notes.append("\(original) is in more than one library with different slides; this one is \(name).") }
                        if let copier { takeMedia(&p, copier) }
                        for path in Set(lost.paths) { missing[path, default: []].append(name) }
                        out.songs.known[ProPresenterPlaylists.key(file)] = p.id
                        out.songs.added.append(name)
                        out.new.append(p)
                    }
                } catch {
                    out.songs.failed.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
        if let copier {
            if mediaFolder {
                let media = Self.media(in: source.workspace.appendingPathComponent("Media"))
                for (i, file) in media.enumerated() {
                    if i % 5 == 0 { progress("Copying media \(i + 1) of \(media.count)") }
                    _ = copier.copy(file.path)
                }
            }
            out.songs.mediaCopied = copier.copied.count
            out.bin = Set(copier.moved.values).sorted().compactMap { MediaRef.from(url: URL(fileURLWithPath: $0)) }
            out.songs.notes += copier.failed.map { "\(($0 as NSString).lastPathComponent) could not be copied (is the disk nearly full?)." }
        }
        out.songs.notes += missing.sorted { $0.key < $1.key }.map { path, users in
            "\((path as NSString).lastPathComponent) was not found on this Mac, used by \(users.joined(separator: ", "))."
        }
        return out
    }

    /// The slides' media, copied in and pointed at the copies.
    nonisolated private static func takeMedia(_ p: inout Presentation, _ copier: MediaCopier) {
        for g in p.groups.indices {
            for s in p.groups[g].slides.indices {
                if let old = p.groups[g].slides[s].media?.path, let new = copier.copy(old) { p.groups[g].slides[s].media?.path = new }
            }
        }
    }

    /// The library a file is in: the folder just under Libraries.
    nonisolated static func libraryName(of file: URL, in libraries: URL) -> String {
        let root = libraries.resolvingSymlinksInPath().pathComponents, path = file.resolvingSymlinksInPath().pathComponents
        return path.count > root.count + 1 ? path[root.count] : libraries.lastPathComponent
    }

    /// Every picture, video and sound under a folder, without the small previews an app keeps for itself.
    nonisolated static func media(in folder: URL) -> [URL] {
        guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [URL] = []
        for case let u as URL in e {
            let name = u.lastPathComponent.lowercased()
            if u.hasDirectoryPath {
                if ["thumbnail", "cache"].contains(where: { name.contains($0) }) { e.skipDescendants() }
            } else if MediaRef.from(url: u) != nil {
                out.append(u)
            }
        }
        return out.sorted { $0.path < $1.path }
    }

    // MARK: Everything

    /// Starts the import; `working`, `progress` and `report` follow it.
    func start(_ source: Source, mediaFolder: Bool) {
        guard !working else { return }
        working = true; report = nil; progress = "Starting"
        Task { @MainActor in
            let r = await Self.run(source, mediaFolder: mediaFolder) { s in
                Task { @MainActor in if self.working { self.progress = s } }
            }
            working = false
            progress = ""
            report = r
            Live.shared.log("ProPresenter import: " + r.lines.joined(separator: " "))
        }
    }

    static func run(_ source: Source, mediaFolder: Bool, progress: @escaping @Sendable (String) -> Void = { _ in }) async -> Report {
        let store = Store.shared
        var r = Report()
        if !store.presentations.isEmpty || !store.show.playlists.isEmpty {
            progress("Backing up this library")
            if Backups.shared.backUp(note: "before ProPresenter import") == nil { r.check.append("The backup before this import could not be made.") }
        }

        let songs = await importSongs(from: source, copyMedia: true, mediaFolder: mediaFolder, progress: progress)
        var line = "Presentations: \(songs.added.count) added"
        if !songs.skipped.isEmpty { line += ", \(songs.skipped.count) already here" }
        if songs.same > 0 { line += ", \(songs.same) repeats left out" }
        if !songs.failed.isEmpty { line += ", \(songs.failed.count) could not be read" }
        r.lines.append(line + ".")
        r.lines.append("Media: \(songs.mediaCopied) files copied.")

        progress("Bringing in playlists")
        let isHere = here.map { ProPresenterPlaylists.key($0.workspace) == ProPresenterPlaylists.key(source.workspace) } ?? false
        let lists = await ProPresenterPlaylists.importPlaylists(workspace: source.workspace, known: songs.known)
        let found = !lists.made.isEmpty || lists.kept > 0
        if found {
            r.lines.append("Playlists: \(lists.made.count) added" + (lists.kept > 0 ? ", \(lists.kept) already here" : "") + ".")
        } else if !isHere {
            r.lines.append("Playlists: none found in this folder.")
        }

        progress("Bringing in props")
        do {
            let props = try await ProPresenterLive.importProps(workspace: source.workspace, ask: isHere)
            r.lines += props.lines.map { $0 + "." }
            r.check += props.check
        } catch { r.check.append("Props did not come over. \(error.localizedDescription)") }

        // What only ProPresenter itself can say, while it is open here.
        if isHere {
            progress("Asking ProPresenter for timers and messages")
            do {
                let live = try await ProPresenterLive.run(playlists: !found)
                r.lines += live.lines.map { $0 + "." }
                let set = setArrangements(await ProPresenterLive.arrangements(), on: lists.made)
                if set > 0 { r.lines.append("Arrangements: \(set) playlist items set.") }
            } catch {
                r.check.append("Timers, messages and playlist arrangements did not come over. \(error.localizedDescription)")
            }
        } else {
            r.check.append("Timers, messages and playlist arrangements come only from ProPresenter open on this Mac.")
        }
        r.check += songs.failed + lists.problems + songs.notes
        store.saveNow()
        return r
    }

    /// Gives playlist items the arrangement ProPresenter plays them in. A playlist is matched by its name and its
    /// whole list of presentations, so two that share a name never swap.
    @discardableResult
    static func setArrangements(_ from: [(playlist: String, items: [(name: String, arrangement: String)])],
                                on made: [ProPresenterPlaylists.Made]) -> Int {
        let store = Store.shared
        var chosen: [UUID: UUID] = [:]                                     // playlist item -> arrangement
        for m in made {
            guard let theirs = from.first(where: { $0.playlist == m.name && $0.items.map(\.name) == m.items.map(\.name) }) else { continue }
            for (mine, their) in zip(m.items, theirs.items) where !their.arrangement.isEmpty {
                let a = store.presentation(mine.presentation)?.arrangements.first { $0.name.caseInsensitiveCompare(their.arrangement) == .orderedSame }
                if let a { chosen[mine.itemID] = a.id }
            }
        }
        guard !chosen.isEmpty else { return 0 }
        store.editShow { show in
            for p in show.playlists.indices {
                for i in show.playlists[p].items.indices {
                    if let a = chosen[show.playlists[p].items[i].id] { show.playlists[p].items[i].arrangementID = a }
                }
            }
        }
        return chosen.count
    }
}
