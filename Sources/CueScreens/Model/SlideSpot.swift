import Foundation

/// Deleting or disabling one slide where it is seen in the grid. An arrangement sings a section several times
/// from one set of slides, so changing the slide itself would change it at every one of them.
extension Presentation {
    /// Where the slides landed after an edit: their play-order index now, or nil for one that is gone.
    typealias Moved = (Int) -> Int?

    /// Takes out the slide at one place in the order shown with `arrangement` (nil is groups as written). Other
    /// times the section is sung keep it. Nil when there is no such slide.
    mutating func deleteSlide(at index: Int, arrangement: UUID?) -> Moved? {
        guard let spot = playOrder(arrangement)[safe: index] else { return nil }
        let moved: Moved = { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
        keepingCues(arrangement, moved) { p in
            if spot.group.slides.count == 1, let at = p.place(spot, arrangement), p.isShared(spot.group.id) {
                // Alone in its section: this time the section is not sung. Its words stay for the others.
                p.arrangements[at.arrangement].groupIDs.remove(at: at.position)
                return
            }
            let gi = p.ownSection(spot, arrangement)
            p.groups[gi].slides.remove(at: spot.slideIndex)
            if p.groups[gi].slides.isEmpty {
                let gone = p.groups.remove(at: gi).id
                for a in p.arrangements.indices { p.arrangements[a].groupIDs.removeAll { $0 == gone } }
            }
        }
        return moved
    }

    /// Turns the slide at one place on or off; the other times its section is sung stay as they are.
    mutating func toggleSlide(at index: Int, arrangement: UUID?) -> Moved? {
        guard let spot = playOrder(arrangement)[safe: index] else { return nil }
        let moved: Moved = { $0 }
        keepingCues(arrangement, moved) { p in
            let gi = p.ownSection(spot, arrangement)
            p.groups[gi].slides[spot.slideIndex].enabled.toggle()
        }
        return moved
    }

    /// Whether the section is sung more than once, counting every arrangement.
    private func isShared(_ group: UUID) -> Bool {
        arrangements.reduce(0) { $0 + $1.groupIDs.filter { $0 == group }.count } > 1
    }

    /// The spot's section in its arrangement: which arrangement, and where in its list. Nil for groups as written.
    private func place(_ spot: PlaySlide, _ arrangement: UUID?) -> (arrangement: Int, position: Int)? {
        guard let a = arrangements.firstIndex(where: { $0.id == arrangement }) else { return nil }
        // `groupIndex` counts only groups that exist.
        let known = Set(groups.map(\.id)), ids = arrangements[a].groupIDs
        return ids.indices.filter { known.contains(ids[$0]) }[safe: spot.groupIndex].map { (a, $0) }
    }

    /// The index of a section used only at this spot: its own when nothing else sings it, else a copy put in its place.
    private mutating func ownSection(_ spot: PlaySlide, _ arrangement: UUID?) -> Int {
        let gi = groups.firstIndex { $0.id == spot.group.id } ?? 0
        guard isShared(spot.group.id), let at = place(spot, arrangement) else { return gi }
        var copy = groups[gi]
        copy.id = UUID()
        for i in copy.slides.indices { copy.slides[i].id = UUID() }
        arrangements[at.arrangement].groupIDs[at.position] = copy.id
        groups.insert(copy, at: gi + 1)
        return gi + 1
    }

    /// Runs an edit and keeps each song timing on the slide it was for. Timings count a slide's repeats in the
    /// chosen arrangement, so an edit in another one leaves them alone.
    private mutating func keepingCues(_ arrangement: UUID?, _ moved: Moved, _ edit: (inout Presentation) -> Void) {
        let old = self
        edit(&self)
        guard arrangement == old.arrangementID else { return }
        func keys(_ p: Presentation) -> [SlideCue] {
            var seen: [UUID: Int] = [:]
            return p.ordered().map { s in
                defer { seen[s.slide.id, default: 0] += 1 }
                return SlideCue(slideID: s.slide.id, occurrence: seen[s.slide.id, default: 0], time: 0)
            }
        }
        let after = keys(self)
        var now: [SlideCue: SlideCue?] = [:]
        for (i, k) in keys(old).enumerated() { now[k] = .some(moved(i).flatMap { after[safe: $0] }) }
        func follow(_ cues: [SlideCue]) -> [SlideCue] {
            cues.compactMap { c in
                guard let to = now[SlideCue(slideID: c.slideID, occurrence: c.occurrence, time: 0)] else { return c }
                return to.map { SlideCue(slideID: $0.slideID, occurrence: $0.occurrence, time: c.time) }
            }
        }
        timeline = follow(timeline)
        otherTimings = otherTimings.mapValues { t in StoredTiming(cues: follow(t.cues), fromMap: t.fromMap) }
    }
}
