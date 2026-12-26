import Foundation

/// Naming slides from the slide grid (Verse, Chorus, Bridge...). A slide shows its section's name, and
/// arrangements, MIDI markers and the guide track find sections by it, so naming a slide puts it in a
/// section of that name rather than only changing the words under it.
extension Presentation {
    /// Names offered besides the ones the presentation already uses.
    var commonSectionNames: [String] {
        kind == .song
            ? ["Intro", "Verse 1", "Verse 2", "Verse 3", "Verse 4", "Verse 5", "Verse 6", "Pre-Chorus", "Chorus", "Chorus 2",
               "Bridge", "Bridge 2", "Tag", "Vamp", "Refrain", "Interlude", "Instrumental", "Turnaround", "Breakdown", "Outro", "Ending"]
            : ["Welcome", "Title", "Scripture", "Point 1", "Point 2", "Point 3", "Point 4", "Point 5", "Quote", "Prayer", "Announcement", "Closing"]
    }

    /// The names its sections have now, in order, each once.
    var usedSectionNames: [String] {
        var seen = Set<String>()
        return groups.map(\.name).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Gives one slide a section name. Alone in its section, the section is renamed. Otherwise the slide leaves
    /// it: the slides before and after stay under the old name, and every arrangement plays the pieces in the
    /// same order as before. It joins the section next to it when that one has the same name, so naming slides
    /// one by one builds one section. The play order never changes. False when there was nothing to change.
    @discardableResult
    mutating func nameSlide(_ slideID: UUID, _ name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let gi = groups.firstIndex(where: { $0.slides.contains { $0.id == slideID } }),
              let si = groups[gi].slides.firstIndex(where: { $0.id == slideID }) else { return false }
        // A label of its own would hide the section's name in the grid.
        let hadLabel = !groups[gi].slides[si].label.isEmpty
        groups[gi].slides[si].label = ""
        guard groups[gi].name != name else { return hadLabel }

        let color = sectionColor(for: name, now: groups[gi])
        guard groups[gi].slides.count > 1 else {
            groups[gi].name = name
            groups[gi].color = color
            joinNeighbours(groups[gi].id)
            return true
        }
        let old = groups[gi]
        let named = SlideGroup(name: name, color: color, slides: [old.slides[si]])
        // The first piece left keeps the old section's id.
        var pieces: [SlideGroup] = []
        let rest = Array(old.slides[(si + 1)...])
        if si > 0 {
            pieces.append(SlideGroup(id: old.id, name: old.name, color: old.color, slides: Array(old.slides[..<si])))
            pieces.append(named)
            if !rest.isEmpty { pieces.append(SlideGroup(name: old.name, color: old.color, slides: rest)) }
        } else {
            pieces = [named, SlideGroup(id: old.id, name: old.name, color: old.color, slides: rest)]
        }
        groups.replaceSubrange(gi...gi, with: pieces)
        for a in arrangements.indices {
            arrangements[a].groupIDs = arrangements[a].groupIDs.flatMap { $0 == old.id ? pieces.map(\.id) : [$0] }
        }
        joinNeighbours(named.id)
        return true
    }

    /// Renames the whole section a slide is in.
    @discardableResult
    mutating func nameSection(of slideID: UUID, _ name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let gi = groups.firstIndex(where: { $0.slides.contains { $0.id == slideID } }),
              let si = groups[gi].slides.firstIndex(where: { $0.id == slideID }) else { return false }
        let hadLabel = !groups[gi].slides[si].label.isEmpty
        groups[gi].slides[si].label = ""
        guard groups[gi].name != name else { return hadLabel }
        groups[gi].color = sectionColor(for: name, now: groups[gi])
        groups[gi].name = name
        return true
    }

    /// The color sections of this kind have in this presentation (an imported song keeps its own colors), else the usual one.
    private func sectionColor(for name: String, now: SlideGroup) -> RGBA {
        func base(_ s: String) -> String { s.lowercased().prefix { !$0.isNumber }.trimmingCharacters(in: .whitespaces) }
        let want = base(name)
        return ([now] + groups).first { base($0.name) == want }?.color ?? SlideGroup.defaultColor(for: name)
    }

    /// Joins a section with the ones beside it that have the same name, where every arrangement plays them together.
    private mutating func joinNeighbours(_ id: UUID) {
        guard var i = groups.firstIndex(where: { $0.id == id }) else { return }
        if i > 0, join(i - 1) { i -= 1 }
        join(i)
    }

    /// Joins section `i + 1` into section `i`.
    @discardableResult
    private mutating func join(_ i: Int) -> Bool {
        guard groups.indices.contains(i + 1) else { return false }
        let a = groups[i], b = groups[i + 1]
        guard a.name.caseInsensitiveCompare(b.name) == .orderedSame,
              arrangements.allSatisfy({ Self.alwaysTogether(a.id, b.id, in: $0.groupIDs) }) else { return false }
        groups[i].slides += b.slides
        groups.remove(at: i + 1)
        for x in arrangements.indices { arrangements[x].groupIDs.removeAll { $0 == b.id } }
        return true
    }

    /// Whether every `a` is followed by a `b`, and every `b` follows an `a`.
    private static func alwaysTogether(_ a: UUID, _ b: UUID, in ids: [UUID]) -> Bool {
        ids.indices.allSatisfy { i in
            if ids[i] == a { return i + 1 < ids.count && ids[i + 1] == b }
            if ids[i] == b { return i > 0 && ids[i - 1] == a }
            return true
        }
    }
}
