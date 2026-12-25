import Foundation
import Observation

/// Moving a whole ProPresenter library here in one step: every presentation in every library, the
/// playlists, the props (as overlays), and the pictures, videos and sounds, copied into this library so nothing depends on
/// ProPresenter afterwards. With ProPresenter open on this Mac, its timers, messages and each
/// playlist's arrangements come too, through its published network API. ProPresenter is only read, never changed.
/// Running it again brings what is new or changed there, and keeps what was changed here.
@MainActor
@Observable
final class ProPresenterLibrary {
    static let shared = ProPresenterLibrary()

    /// Where a library is: the folder that holds everything, and the folder with the presentations.
    struct Source: Sendable, Equatable { var workspace: URL; var libraries: URL }

    struct Report { var lines: [String] = []; var check: [String] = []; var file: URL? }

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
        var added: [String] = [], updated: [String] = [], skipped: [String] = [], failed: [String] = [], notes: [String] = []
        var same = 0                         // files that repeat one already brought in
        var known: [String: UUID] = [:]      // file (ProPresenterPlaylists.key) -> the presentation it became
        var mediaCopied = 0
        var files = 0                        // presentation files found
        var stamps: [String: ProPresenterUpdate.Record.Stamp] = [:]
    }

    private struct Loaded: @unchecked Sendable {
        var songs = Songs()
        var new: [Presentation] = []
        var changed: [Presentation] = []
        var bin: [MediaRef] = []
    }

    /// What is here already, for the reading task.
    private struct Known: @unchecked Sendable {
        var presentations: [UUID: Presentation]
        var stamps: [String: ProPresenterUpdate.Record.Stamp]
        var update: Bool
    }

    /// Reads every presentation and adds the new ones. With `copyMedia`, the files their slides show are copied
    /// into this library; with `mediaFolder` too, so is everything in ProPresenter's own Media folder, and all of
    /// it is added to the media bin. With `update`, one already here takes ProPresenter's newer version when
    /// nothing changed here would be lost (`ProPresenterUpdate.step`); the caller makes a backup first.
    static func importSongs(from source: Source, copyMedia: Bool = false, mediaFolder: Bool = false, update: Bool = false,
                            stamps: [String: ProPresenterUpdate.Record.Stamp] = [:],
                            progress: @escaping @Sendable (String) -> Void = { _ in }) async -> Songs {
        let store = Store.shared
        let existing = Dictionary(store.presentations.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a })
        let mediaDir = store.mediaDir
        let known = Known(presentations: Dictionary(store.presentations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), stamps: stamps, update: update)
        let folders = mediaFolder ? ProPresenterPlaylists.mediaFolders(for: source.workspace, here: isHere(source)) : []
        let loaded = await Task.detached(priority: .userInitiated) {
            load(source, existing: existing, known: known, folders: folders, mediaDir: mediaDir, copyMedia: copyMedia, mediaFolder: mediaFolder, progress: progress)
        }.value
        progress("Adding \(loaded.new.count) presentations")
        store.withoutUndo {
            store.add(loaded.new)
            for p in loaded.changed { store.update(p, modified: p.modified) }
            let have = Set(store.show.media.map(\.path))
            let bin = loaded.bin.filter { !have.contains($0.path) }
            if !bin.isEmpty { store.editShow { $0.media += bin } }
        }
        return loaded.songs
    }

    nonisolated private static func load(_ source: Source, existing: [String: UUID], known: Known, folders: [URL], mediaDir: URL, copyMedia: Bool, mediaFolder: Bool,
                                         progress: @Sendable (String) -> Void) -> Loaded {
        var out = Loaded()
        var namer = Namer(existing: existing)
        let copier = copyMedia ? MediaCopier(into: mediaDir) : nil
        var missing: [String: [String]] = [:]                              // media path -> presentations that use it
        var unsupported: [String: [String]] = [:]
        var blank: [String] = []
        let inside = copier.map { _ in mediaDir.standardizedFileURL.path + "/" }
        let files = ProPresenterImport.files(under: source.libraries)
        out.songs.files = files.count
        func note(_ lost: MissingMedia, _ name: String) {
            for path in Set(lost.paths) { missing[path, default: []].append(name) }
            for path in Set(lost.unsupported) { unsupported[path, default: []].append(name) }
        }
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
                        out.songs.known[ProPresenterPlaylists.key(file)] = id
                        guard known.update, let mine = known.presentations[id] else { out.songs.skipped.append(p.name); return }
                        // Copied first, so a picture changed under the same file name counts as a change.
                        if let copier { takeMedia(&p, copier) }
                        note(lost, p.name)
                        let stamp = known.stamps[id.uuidString]
                        let theirs = ProPresenterUpdate.fingerprint(p)
                        switch ProPresenterUpdate.step(existing: mine, incoming: p, stamp: stamp, lossy: !lost.paths.isEmpty) {
                        case .same:
                            out.songs.skipped.append(p.name)
                            let ours = ProPresenterUpdate.fingerprint(mine)
                            if stamp == nil { out.songs.stamps[id.uuidString] = .init(ours: ours, theirs: theirs) }
                            // The same slides, still showing files outside this library.
                            if let inside, let copier, ours == theirs {
                                var moved = mine
                                takeMedia(&moved, copier)
                                if moved != mine, moved.groups.flatMap(\.slides).flatMap(ProPresenterUpdate.files).contains(where: { $0.path.hasPrefix(inside) }) {
                                    out.changed.append(moved)
                                }
                            }
                        case .update:
                            let new = ProPresenterUpdate.merged(p, into: mine, untouched: stamp != nil)
                            out.songs.updated.append(p.name)
                            out.songs.stamps[id.uuidString] = .init(ours: ProPresenterUpdate.fingerprint(new), theirs: theirs)
                            out.changed.append(new)
                        case .keep(let why):
                            out.songs.skipped.append(p.name)
                            out.songs.notes.append("\(p.name) is different in ProPresenter and was left as it is here: \(why).")
                        }
                    case .same(let id):
                        out.songs.same += 1
                        out.songs.known[ProPresenterPlaylists.key(file)] = id
                    case .add(let name):
                        p.name = name
                        if name != original { out.songs.notes.append("\(original) is in more than one library with different slides; this one is \(name).") }
                        if let copier { takeMedia(&p, copier) }
                        note(lost, name)
                        let slides = p.groups.flatMap(\.slides)
                        if !slides.isEmpty, slides.allSatisfy({ $0.elements.isEmpty && $0.media == nil && $0.audio == nil }) { blank.append(name) }
                        let print = ProPresenterUpdate.fingerprint(p)
                        out.songs.stamps[p.id.uuidString] = .init(ours: print, theirs: print)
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
                // Its Media folder, and what its media bins show from anywhere else.
                let media = folders.flatMap(Self.media(in:)) + ProPresenterPlaylists.binMedia(workspace: source.workspace).map(\.url)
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
        out.songs.notes += unsupported.sorted { $0.key < $1.key }.map { path, users in
            "\((path as NSString).lastPathComponent) is a kind of file this app can't show, used by \(users.joined(separator: ", "))."
        }
        if !blank.isEmpty { out.songs.notes.append("Came over with nothing on their slides: \(blank.joined(separator: ", ")).") }
        return out
    }

    /// Whether a source is the library ProPresenter uses on this Mac.
    static func isHere(_ source: Source) -> Bool {
        here.map { ProPresenterPlaylists.key($0.workspace) == ProPresenterPlaylists.key(source.workspace) } ?? false
    }

    /// The slides' media, copied in and pointed at the copies.
    nonisolated private static func takeMedia(_ p: inout Presentation, _ copier: MediaCopier) {
        for g in p.groups.indices {
            for s in p.groups[g].slides.indices {
                func take(_ m: inout MediaRef?) { if let old = m?.path, let new = copier.copy(old) { m?.path = new } }
                take(&p.groups[g].slides[s].media)
                take(&p.groups[g].slides[s].audio)
                for e in p.groups[g].slides[s].elements.indices {
                    take(&p.groups[g].slides[s].elements[e].media)
                    if case .media(let m)? = p.groups[g].slides[s].elements[e].source {
                        var filled: MediaRef? = m
                        take(&filled)
                        p.groups[g].slides[s].elements[e].source = filled.map { .media($0) }
                    }
                }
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
        var safe = true                                                    // nothing here is changed without a backup
        if !store.presentations.isEmpty || !store.show.playlists.isEmpty {
            progress("Backing up this library")
            if Backups.shared.backUp(note: "before ProPresenter import") == nil {
                safe = false
                r.check.append("The backup before this import could not be made, so nothing already here was updated.")
            }
        }

        var record = ProPresenterUpdate.Record.load(from: store.root)
        let songs = await importSongs(from: source, copyMedia: true, mediaFolder: mediaFolder, update: safe, stamps: record.presentations, progress: progress)
        record.presentations.merge(songs.stamps) { _, new in new }
        r.lines.append("Read \(songs.files) presentation files from \((source.workspace.path as NSString).abbreviatingWithTildeInPath).")
        if songs.files == 0 { r.check.append("No presentations could be read there. If it has some, allow Innovation Screens in System Settings > Privacy & Security > Files and Folders, then import again.") }
        var line = "Presentations: \(songs.added.count) added"
        if !songs.updated.isEmpty { line += ", \(songs.updated.count) updated" }
        if !songs.skipped.isEmpty { line += ", \(songs.skipped.count) already here" }
        if songs.same > 0 { line += ", \(songs.same) repeats left out" }
        if !songs.failed.isEmpty { line += ", \(songs.failed.count) could not be read" }
        r.lines.append(line + ".")

        progress("Bringing in playlists")
        let isHere = Self.isHere(source)
        let lists = await ProPresenterPlaylists.importPlaylists(workspace: source.workspace, known: songs.known, fill: safe, copyMedia: true, seen: record.playlists)
        record.playlists.merge(lists.seen) { _, new in new }
        record.save(to: store.root)
        r.lines.append("Media: \(songs.mediaCopied + lists.mediaCopied) files copied.")
        let found = !lists.made.isEmpty || lists.kept > 0
        if found {
            r.lines.append("Playlists: \(lists.made.count) added" + (lists.kept > 0 ? ", \(lists.kept) already here" : "") + ".")
            if !lists.filled.isEmpty { r.lines.append("Playlists that got what they were missing: \(lists.filled.joined(separator: ", ")).") }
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
                let absent = notHere(await ProPresenterLive.presentationNames())
                if !absent.isEmpty { r.check.append("ProPresenter lists these, and they are not here: \(absent.joined(separator: ", ")).") }
            } catch {
                r.check.append("Timers, messages and playlist arrangements did not come over. \(error.localizedDescription)")
            }
        } else {
            r.check.append("Timers, messages and playlist arrangements come only from ProPresenter open on this Mac.")
        }
        for other in ProPresenterPlaylists.workspaces() where isHere && ProPresenterPlaylists.key(other) != ProPresenterPlaylists.key(source.workspace) {
            let count = ProPresenterImport.files(under: other.appendingPathComponent("Libraries")).count
            if count > 0 {
                r.check.append("Another ProPresenter library with \(count) presentations is at \((other.path as NSString).abbreviatingWithTildeInPath). If something is missing, bring it in with Choose a folder.")
            }
        }
        r.check += songs.failed + lists.problems + songs.notes
        store.saveNow()
        r.file = save(r, updated: songs.updated, added: songs.added)
        return r
    }

    /// The names ProPresenter lists that no presentation here has.
    static func notHere(_ names: [String]) -> [String] {
        let mine = Set(Store.shared.presentations.map { $0.name.lowercased() })
        return Set(names).filter { !mine.contains($0.lowercased()) && !mine.contains(ProPresenterImport.cleanTitle($0).lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The whole report as a text file in the library, to read later or send to whoever helps with a move.
    private static func save(_ r: Report, updated: [String], added: [String]) -> URL? {
        guard !Store.readOnly else { return nil }
        let file = Store.shared.root.appendingPathComponent("ProPresenter import report.txt")
        var text = ["ProPresenter import, " + Date().formatted(date: .long, time: .shortened), ""] + r.lines
        for (title, list) in [("Check before the service", r.check), ("Updated", updated), ("Added", added)] where !list.isEmpty {
            text += ["", title] + list.map { "- " + $0 }
        }
        return (try? Data(text.joined(separator: "\n").utf8).write(to: file, options: .atomic)) == nil ? nil : file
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
