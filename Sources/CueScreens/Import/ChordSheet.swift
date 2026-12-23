import Foundation

/// The rules behind the chord editors: reading a line into words and placed chords, writing it back,
/// and moving chords between keys, sections and changed words. No views here, so it can be tested alone.
enum ChordSheet {
    /// A chord and the letter it sits over (counted from the start of the line).
    struct Placed: Equatable { var at: Int; var chord: String }

    // MARK: One line

    static func read(_ marked: String) -> (text: String, placed: [Placed]) {
        var text = ""
        var placed: [Placed] = []
        for seg in ChordChart.segments(marked) {
            if let c = seg.chord { placed.append(Placed(at: text.count, chord: c)) }
            text += seg.text
        }
        return (text, placed)
    }

    /// Words and placed chords back into "[G]words". A chord past the last word is held there by spaces,
    /// and spaces no chord needs any more are dropped.
    static func write(_ text: String, _ placed: [Placed]) -> String {
        var chars = Array(text)
        let last = placed.map(\.at).max() ?? 0
        while chars.count > last, chars.last == " " { chars.removeLast() }
        while chars.count < last { chars.append(" ") }
        var out = ""
        for i in 0...chars.count {
            for p in placed where p.at == i { out += "[\(p.chord)]" }
            if i < chars.count { out.append(chars[i]) }
        }
        return out
    }

    /// A chord as typed, tidied: no brackets (they mark chords in the saved text), and "em7" or "d/f#" with
    /// its note names in capitals. Anything that isn't a chord (N.C., x2) stays as typed.
    static func tidy(_ typed: String) -> String {
        let t = typed.filter { $0 != "[" && $0 != "]" && !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        guard let first = t.first, "abcdefg".contains(first.lowercased()) else { return t }
        var parts = t.components(separatedBy: "/")
        for i in parts.indices where i == 0 || i == parts.count - 1 {
            if let f = parts[i].first, "abcdefg".contains(f) { parts[i] = f.uppercased() + parts[i].dropFirst() }
        }
        let c = parts.joined(separator: "/")
        // Only when what follows the note looks like a chord: "bridge" or "add" is a word.
        guard let parsed = Transpose.parse(c),
              parsed.quality.range(of: #"^(maj|min|m|M|dim|aug|sus|add|no|alt|[0-9#b+()/°ø-])*$"#, options: .regularExpression) != nil else { return t }
        return c
    }

    // MARK: A slide

    /// The chord-marked words a slide's editor starts from: its chords, else its plain words.
    static func marked(_ s: Slide) -> String { s.chords ?? s.plainText }

    /// The slide's chords in the key the band plays in.
    static func shown(_ s: Slide, in p: Presentation) -> String {
        move(marked(s), from: p.chartKey, to: p.playKey ?? p.chartKey)
    }

    /// Saves a slide's chords, given in the playing key, in the chart's key. Words left with no chords have none.
    static func set(_ shown: String, on slide: UUID, in p: inout Presentation) {
        // Without a recorded key the chart's key is worked out from its chords, so a new chord could change it
        // and move every other one. Record it before the first change to a song that plays in another key.
        if p.key == nil, let play = p.playKey { p.key = p.chartKey ?? play }
        let from = p.playKey ?? p.chartKey, to = p.chartKey
        edit(slide, in: &p) { $0.chords = hasChords(shown) ? move(shown, from: from, to: to) : nil }
    }

    static func hasChords(_ marked: String) -> Bool { ChordChart.segments(marked).contains { $0.chord != nil } }

    private static func edit(_ slide: UUID, in p: inout Presentation, _ body: (inout Slide) -> Void) {
        for g in p.groups.indices {
            if let s = p.groups[g].slides.firstIndex(where: { $0.id == slide }) { body(&p.groups[g].slides[s]); return }
        }
    }

    private static func move(_ marked: String, from: String?, to: String?) -> String {
        guard from != to else { return marked }
        return marked.components(separatedBy: "\n").map { Transpose.line($0, from: from, to: to, numbers: false) }.joined(separator: "\n")
    }

    // MARK: Words that changed

    /// The slide's words were edited after its chords were made, so the stage still shows the old ones.
    /// Case, punctuation and spacing don't count.
    static func wordsChanged(_ s: Slide) -> Bool {
        guard let c = s.chords else { return false }
        func letters(_ t: String) -> String { t.lowercased().filter { $0.isLetter || $0.isNumber } }
        return letters(ChordChart.stripChords(c)) != letters(s.plainText)
    }

    /// The same chords over new words: each stays on its letter where that letter is still there,
    /// and otherwise moves to where it was taken out.
    static func reword(_ marked: String, to words: String) -> String {
        let (text, placed) = read(marked)
        let old = Array(text), new = Array(words)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let o, _, _): removed.insert(o)
            case .insert(let o, _, _): inserted.insert(o)
            }
        }
        var spot: [Int] = []
        var j = 0
        for i in old.indices {
            if removed.contains(i) { spot.append(j); continue }
            while inserted.contains(j) { j += 1 }
            spot.append(j)
            j += 1
        }
        spot.append(new.count)
        return write(words, placed.map { Placed(at: min(spot[$0.at], new.count), chord: $0.chord) })
    }

    static func useSlideWords(_ slide: UUID, in p: inout Presentation) {
        edit(slide, in: &p) { s in if let c = s.chords { s.chords = reword(c, to: s.plainText) } }
    }

    // MARK: Section to section

    /// One line's chords over another line's words, word for word: the chord on the third word goes on the third word.
    static func carry(_ source: String, onto words: String) -> String {
        let (text, placed) = read(source)
        let from = wordRanges(text), to = wordRanges(words)
        let end = words.count
        let sourceEnd = from.last?.upperBound ?? 0
        return write(words, placed.map { c in
            var at = end
            if c.at >= sourceEnd {
                at = end + (c.at - sourceEnd)                                   // after the last word stays after it
            } else if let w = from.lastIndex(where: { $0.lowerBound <= c.at }) {
                if to.indices.contains(w) { at = min(to[w].lowerBound + (c.at - from[w].lowerBound), to[w].upperBound - 1) }
            } else {
                at = 0
            }
            return Placed(at: at, chord: c.chord)
        })
    }

    private static func wordRanges(_ s: String) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start: Int?
        for (i, c) in s.enumerated() {
            if c == " " { if let b = start { out.append(b..<i); start = nil } } else if start == nil { start = i }
        }
        if let b = start { out.append(b..<s.count) }
        return out
    }

    /// Gives one section another's chords, line by line. Lines past the end of the first keep what they have.
    static func copy(from: UUID, to: UUID, in p: inout Presentation) {
        guard from != to, let a = p.groups.first(where: { $0.id == from }), let b = p.groups.firstIndex(where: { $0.id == to }) else { return }
        func blank(_ l: String) -> Bool { l.trimmingCharacters(in: .whitespaces).isEmpty }
        let source = a.slides.flatMap { marked($0).components(separatedBy: "\n") }.filter { !blank($0) }
        var next = 0
        for s in p.groups[b].slides.indices {
            let slide = p.groups[b].slides[s]
            let kept = marked(slide).components(separatedBy: "\n")
            let lines = slide.plainText.components(separatedBy: "\n").enumerated().map { i, words -> String in
                guard !blank(words) else { return words }
                defer { next += 1 }
                if next < source.count { return carry(source[next], onto: words) }
                return kept.indices.contains(i) && ChordChart.stripChords(kept[i]).trimmingCharacters(in: .whitespaces) == words.trimmingCharacters(in: .whitespaces) ? kept[i] : words
            }
            // A section with no words (an instrumental) keeps its own chords.
            guard lines.contains(where: { !blank($0) }) else { continue }
            let joined = lines.joined(separator: "\n")
            p.groups[b].slides[s].chords = hasChords(joined) ? joined : nil
        }
    }

    static func clear(group: UUID, in p: inout Presentation) {
        guard let g = p.groups.firstIndex(where: { $0.id == group }) else { return }
        for s in p.groups[g].slides.indices { p.groups[g].slides[s].chords = nil }
    }

    // MARK: Keys

    /// The keys to choose from: minor ones for a song in a minor key, so its chords keep their shape.
    static func keys(for p: Presentation) -> [String] {
        (p.playKey ?? p.chartKey ?? "").hasSuffix("m") ? Transpose.keys.map { $0 + "m" } : Transpose.keys
    }

    /// Plays the song in another key: every chord moves. A song with no key yet takes this one as its own.
    static func play(in k: String, _ p: inout Presentation) {
        if p.chartKey == nil { p.key = k; p.playKey = nil } else { p.key = p.chartKey; p.playKey = k }
    }

    /// Corrects the key's name. The chords stay as they read now.
    static func call(_ k: String, _ p: inout Presentation) {
        let from = p.chartKey, to = p.playKey ?? from
        for g in p.groups.indices {
            for s in p.groups[g].slides.indices {
                if let c = p.groups[g].slides[s].chords { p.groups[g].slides[s].chords = move(c, from: from, to: to) }
            }
        }
        p.key = k; p.playKey = nil
    }

    /// The chords a song in this key is most likely to use, the common ones first.
    static func inKey(_ key: String) -> [String] {
        let minor = key.hasSuffix("m")
        let base = minor ? ["Am", "F", "C", "G", "Dm", "Em", "E", "G/B", "C/E", "Am7", "Asus"]
                         : ["C", "F", "G", "Am", "Dm", "Em", "C/E", "G/B", "Bb", "Csus", "Gsus", "Am7", "F2"]
        return base.map { Transpose.chord($0, from: minor ? "Am" : "C", to: key) }
    }

    /// Every chord the song uses, in the playing key, in the order they first come.
    static func used(in p: Presentation) -> [String] {
        var out: [String] = []
        for s in p.groups.flatMap(\.slides) where s.chords != nil {
            for seg in ChordChart.segments(shown(s, in: p)) { if let c = seg.chord, !c.isEmpty, !out.contains(c) { out.append(c) } }
        }
        return out
    }
}
