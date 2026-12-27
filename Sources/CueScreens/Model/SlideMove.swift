import Foundation

/// Moving slides by hand in the slide grid. A song moves whole sections, so its
/// words stay together; every other presentation moves one slide at a time.
extension Presentation {
    /// Whether a drag moves the whole section rather than one slide.
    var movesWholeSections: Bool { kind == .song }

    /// Moves play-order slide `from` to the place of play-order slide `to`, in the order
    /// shown with `arrangement` (nil is groups as written): its section for a song, the
    /// slide itself for anything else. False when nothing moved.
    @discardableResult
    mutating func moveSlides(from: Int, to: Int, arrangement: UUID?) -> Bool {
        movesWholeSections ? moveSection(from: from, to: to, arrangement: arrangement)
                           : moveSlide(from: from, to: to, arrangement: arrangement)
    }

    /// Moves the section that holds play-order slide `from` to the place of the section
    /// holding slide `to`: after it when moving later, before it when moving earlier. In an
    /// arrangement only that place in the arrangement moves (a repeated chorus stays
    /// where its other times are); as written, the group itself moves.
    @discardableResult
    mutating func moveSection(from: Int, to: Int, arrangement: UUID?) -> Bool {
        let o = playOrder(arrangement)
        guard o.indices.contains(from), o.indices.contains(to) else { return false }
        let a = o[from].groupIndex, b = o[to].groupIndex
        guard a != b else { return false }
        var (ai, ids) = groupSequence(arrangement)
        guard ids.indices.contains(a), ids.indices.contains(b) else { return false }
        ids.insert(ids.remove(at: a), at: b)
        if let ai {
            arrangements[ai].groupIDs = ids
        } else {
            let byID = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            groups = ids.compactMap { byID[$0] }
        }
        return true
    }

    /// Moves one slide to the place of another, into that slide's group: after it when
    /// moving later, before it when moving earlier. A slide that is alone in its group,
    /// dropped on another lone slide, moves with its group so it keeps its name and colour
    /// (a sermon template's Title, Scripture and Point groups). One that leaves its group
    /// keeps the group's name as its label, and a group left empty is removed unless an
    /// arrangement uses it.
    @discardableResult
    mutating func moveSlide(from: Int, to: Int, arrangement: UUID?) -> Bool {
        let o = playOrder(arrangement)
        guard o.indices.contains(from), o.indices.contains(to), from != to else { return false }
        let src = o[from], dst = o[to]
        guard src.slide.id != dst.slide.id,
              let sg = groups.firstIndex(where: { $0.id == src.group.id }),
              let dg = groups.firstIndex(where: { $0.id == dst.group.id }),
              let si = groups[sg].slides.firstIndex(where: { $0.id == src.slide.id }) else { return false }
        if sg != dg, groups[sg].slides.count == 1, groups[dg].slides.count == 1 {
            return moveSection(from: from, to: to, arrangement: arrangement)
        }
        var slide = groups[sg].slides.remove(at: si)
        if sg != dg, slide.label.isEmpty { slide.label = groups[sg].name }
        guard let di = groups[dg].slides.firstIndex(where: { $0.id == dst.slide.id }) else { return false }
        groups[dg].slides.insert(slide, at: from < to ? di + 1 : di)
        if groups[sg].slides.isEmpty, !arrangements.contains(where: { $0.groupIDs.contains(groups[sg].id) }) {
            groups.remove(at: sg)
        }
        return true
    }

    /// Moves one slide into a section, before one of its slides or (nil) at its end. It takes that section's name, and
    /// plays wherever arrangements sing it. A section left empty stays, ready for another slide. False when nothing moved.
    @discardableResult
    mutating func moveSlide(_ id: UUID, toSection group: UUID, before: UUID?) -> Bool {
        guard id != before, let sg = groups.firstIndex(where: { $0.slides.contains { $0.id == id } }),
              let si = groups[sg].slides.firstIndex(where: { $0.id == id }),
              let dg = groups.firstIndex(where: { $0.id == group }),
              before == nil || groups[dg].slides.contains(where: { $0.id == before }) else { return false }
        let was = groups[dg].slides.map(\.id)
        let slide = groups[sg].slides.remove(at: si)
        let at = groups[dg].slides.firstIndex { $0.id == before } ?? groups[dg].slides.count
        groups[dg].slides.insert(slide, at: at)
        return groups[dg].slides.map(\.id) != was
    }

    /// Puts a copy of a slide right after it. The copy's id, or nil when the slide is gone.
    mutating func duplicateSlide(_ id: UUID) -> UUID? {
        guard let g = groups.firstIndex(where: { $0.slides.contains { $0.id == id } }),
              let i = groups[g].slides.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = groups[g].slides[i]
        copy.id = UUID()
        groups[g].slides.insert(copy, at: i + 1)
        return copy.id
    }

    /// Deletes a slide from its section, which stays when it is left empty. The slide to go to: the next one in the
    /// section, else the one before, else the first there is.
    mutating func deleteSlide(_ id: UUID) -> UUID? {
        if let g = groups.firstIndex(where: { $0.slides.contains { $0.id == id } }),
           let i = groups[g].slides.firstIndex(where: { $0.id == id }) {
            groups[g].slides.remove(at: i)
            let left = groups[g].slides
            if let near = left[safe: i] ?? left.last { return near.id }
        }
        return groups.lazy.flatMap(\.slides).first?.id
    }

    /// The slides in the order shown with `arrangement`.
    func playOrder(_ arrangement: UUID?) -> [PlaySlide] {
        var q = self
        q.arrangementID = arrangement
        return q.ordered()
    }

    /// The groups in play order, as `ordered` walks them: the arrangement's (its
    /// index, and only groups that exist), else as written.
    private func groupSequence(_ arrangement: UUID?) -> (Int?, [UUID]) {
        if let a = arrangement, let ai = arrangements.firstIndex(where: { $0.id == a }) {
            let known = Set(groups.map(\.id))
            return (ai, arrangements[ai].groupIDs.filter { known.contains($0) })
        }
        return (nil, groups.map(\.id))
    }
}
