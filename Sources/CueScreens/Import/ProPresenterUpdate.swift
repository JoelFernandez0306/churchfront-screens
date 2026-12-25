import CryptoKit
import Foundation

/// What a second import does with a presentation that is already here. ProPresenter's newer slides and pictures
/// come in, in place, so playlists keep pointing at it; anything changed here since is kept and told.
enum ProPresenterUpdate {
    /// What the last import saw, kept beside the library. `ours` is the presentation as it was left here,
    /// `theirs` the one ProPresenter had, so a change on either side can be told from the other.
    struct Record: Codable {
        struct Stamp: Codable, Equatable { var ours: String; var theirs: String }
        var presentations: [String: Stamp] = [:]        // presentation id -> stamp
        var playlists: [String: [String]] = [:]         // lower case name -> the items ProPresenter had

        static func file(in library: URL) -> URL { library.appendingPathComponent("ProPresenter import.json") }
        static func load(from library: URL) -> Record {
            (try? Data(contentsOf: file(in: library))).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? Record()
        }
        func save(to library: URL) {
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys]
            try? e.encode(self).write(to: Record.file(in: library), options: .atomic)
        }
    }

    enum Step: Equatable {
        case same                    // nothing new in ProPresenter
        case update                  // ProPresenter's version goes in
        case keep(String)            // they differ, and this one stays, for this reason
    }

    /// `lossy` is true when some of ProPresenter's media could not be found, so its version may show less.
    static func step(existing: Presentation, incoming: Presentation, stamp: Record.Stamp?, lossy: Bool) -> Step {
        let mine = fingerprint(existing), theirs = fingerprint(incoming)
        if mine == theirs || stamp?.theirs == theirs { return .same }
        let gains = media(existing).isSubset(of: media(incoming))
        if lossy && !gains { return .keep("some of its media in ProPresenter was not found") }
        if let stamp { return stamp.ours == mine ? .update : .keep("changed here and in ProPresenter since the last import") }
        // Another song or a rebuilt one that only shares the name.
        guard related(existing, incoming) else { return .keep("this one was not made from ProPresenter's") }
        // The same words, with pictures or videos this one lacks.
        if gains && words(existing) == words(incoming) { return .update }
        return incoming.modified.timeIntervalSince(existing.modified) > 1 ? .update : .keep("changed here after ProPresenter's was last saved")
    }

    /// ProPresenter's slides in the presentation that is already here, which keeps its id, look, key and timing.
    /// A slide that is still there keeps what was added to it here. `untouched` means nothing was changed here,
    /// so a background taken away in ProPresenter goes away here too.
    static func merged(_ incoming: Presentation, into existing: Presentation, untouched: Bool) -> Presentation {
        var p = existing
        let old = Dictionary(existing.groups.flatMap(\.slides).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        p.groups = incoming.groups
        for g in p.groups.indices {
            for i in p.groups[g].slides.indices {
                guard let was = old[p.groups[g].slides[i].id] else { continue }
                var s = p.groups[g].slides[i]
                if var m = was.media, s.media?.name == m.name {           // its fit and trim, on the library's copy
                    m.path = s.media?.path ?? m.path
                    s.media = m
                } else if s.media == nil && !untouched {
                    s.media = was.media
                }
                if s.elements.allSatisfy({ $0.kind == .text }), was.elements.allSatisfy({ $0.kind == .text }),
                   s.elements.map(\.text) == was.elements.map(\.text) { s.elements = was.elements }
                s.audio = s.audio ?? was.audio
                s.actions = was.actions
                s.autoAdvance = was.autoAdvance
                s.transition = was.transition
                s.mediaTransition = was.mediaTransition
                s.background = s.background ?? was.background
                s.cuesBy = was.cuesBy
                p.groups[g].slides[i] = s
            }
        }
        // ProPresenter's arrangements, and any made here that still have their groups.
        let groups = Set(p.groups.map(\.id)), theirs = Set(incoming.arrangements.map(\.id))
        p.arrangements = incoming.arrangements + existing.arrangements.filter { a in
            !theirs.contains(a.id) && !a.groupIDs.isEmpty && a.groupIDs.allSatisfy(groups.contains)
                && !incoming.arrangements.contains { $0.name.caseInsensitiveCompare(a.name) == .orderedSame }
        }
        if !p.arrangements.contains(where: { $0.id == p.arrangementID }) { p.arrangementID = incoming.arrangementID }
        if p.ccli == CCLIInfo() { p.ccli = incoming.ccli }
        p.modified = incoming.modified
        return p
    }

    /// Whether one was made from the other: ProPresenter's own slide and group ids are kept by the import.
    static func related(_ a: Presentation, _ b: Presentation) -> Bool {
        func ids(_ p: Presentation) -> Set<UUID> { Set(p.groups.map(\.id) + p.groups.flatMap(\.slides).map(\.id)) }
        return !ids(a).isDisjoint(with: ids(b))
    }

    /// Everything a slide shows or plays from a file.
    static func files(_ s: Slide) -> [MediaRef] {
        [s.media, s.audio].compactMap { $0 } + s.elements.compactMap { (e: SlideElement) -> MediaRef? in
            if case .media(let m)? = e.source { return m }
            return e.media
        }
    }

    static func media(_ p: Presentation) -> Set<String> {
        Set(p.groups.flatMap(\.slides).flatMap(files).map(\.name))
    }

    /// The words and order, whatever the pictures.
    static func words(_ p: Presentation) -> [[String]] {
        p.groups.map { g in [g.name] + g.slides.map { s in s.elements.map(\.text).filter { !$0.isEmpty }.sorted().joined(separator: "\n") } }
    }

    /// What a presentation says and shows, the same on every launch, whatever its ids and dates.
    static func fingerprint(_ p: Presentation) -> String {
        var parts: [String] = []
        for g in p.groups {
            parts.append("group " + g.name)
            for s in g.slides {
                parts.append("slide \(s.label)|\(s.notes)|\(s.enabled)")
                parts += s.elements.map(\.text).filter { !$0.isEmpty }.sorted().map { "text " + $0 }
                parts.append("media " + (s.media?.name ?? "") + "|" + (s.audio?.name ?? ""))
                for e in s.elements where e.media != nil || e.source != nil {
                    let name = files(Slide(elements: [e])).first?.name ?? ""
                    parts.append("object \(name) \(Int(e.box.x.rounded())) \(Int(e.box.y.rounded())) \(Int(e.box.w.rounded())) \(Int(e.box.h.rounded()))")
                }
            }
        }
        for a in p.arrangements {
            parts.append("arrangement \(a.name) " + a.groupIDs.map { id in "\(p.groups.firstIndex { $0.id == id } ?? -1)" }.joined(separator: ","))
        }
        return SHA256.hash(data: Data(parts.joined(separator: "\u{1f}").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Playlists

    /// An item as the record and the comparison know it; nil for headers and placeholders, which people reword.
    static func key(_ item: PlaylistItem) -> String? {
        switch item.kind {
        case .presentation(let id): "p:" + id.uuidString
        case .media(let m): "m:" + m.name.lowercased()
        case .header, .placeholder: nil
        }
    }

    /// The songs and media ProPresenter's playlist has and this one lacks, put in after the item they follow
    /// there. `seen` is what the last import found, so something taken out here since stays out.
    static func missing(from existing: [PlaylistItem], in incoming: [PlaylistItem], seen: Set<String>?) -> (items: [PlaylistItem], added: Int) {
        var out = existing, added = 0, after = -1
        var used = Set<UUID>()
        for item in incoming {
            guard let k = key(item) else { continue }
            if let i = out.firstIndex(where: { key($0) == k && !used.contains($0.id) }) {
                used.insert(out[i].id)
                after = i
            } else if seen?.contains(k) != true {
                after = min(after + 1, out.count)
                out.insert(item, at: after)
                used.insert(item.id)
                added += 1
            }
        }
        return (out, added)
    }
}
