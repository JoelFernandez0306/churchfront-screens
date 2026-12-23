import SwiftUI

/// The chord sheet for one slide: the words with chords above them. Drag a
/// chord to move it, click it to change or delete it, click in the words to
/// add one. Shown in the key the band plays in; saved in the chart's key.
struct ChordEditor: View {
    @Binding var slide: Slide
    var presentation: Presentation
    /// Moves to the full chord editor.
    var openFull: (() -> Void)? = nil
    @State private var asText = false

    private var from: String? { presentation.chartKey }
    private var shownKey: String? { presentation.playKey ?? presentation.chartKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caps("Chords" + (shownKey.map { " · Key \($0)" } ?? ""))
                Spacer()
                if let openFull { OpenChordEditorButton(action: openFull) }
                if slide.chords != nil {
                    Toggle("Edit as text", isOn: $asText).toggleStyle(.checkbox).font(Signal.bodySm)
                    Button("Remove") { slide.chords = nil }.buttonStyle(.link).font(Signal.bodySm)
                }
            }
            if slide.chords == nil {
                HStack {
                    Text("This slide has no chords.").font(Signal.bodySm).foregroundStyle(Signal.inkMuted)
                    Button("Add chords") { slide.chords = slide.plainText }.buttonStyle(.link).font(Signal.bodySm)
                }
            } else if asText {
                TextEditor(text: Binding(get: { shown }, set: { store($0) }))
                    .font(Signal.mono(14))
                    .frame(minHeight: 80)
                    .scrollContentBackground(.hidden)
                    .padding(6).background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
                Text("Put a chord in brackets right before the syllable it lands on: [G]Amazing [D]grace.")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(shown.components(separatedBy: "\n").enumerated()), id: \.offset) { i, line in
                        ChordLineEditor(line: line, chips: shownKey.map(ChordSheet.inKey) ?? [], onChange: { newLine in
                            var lines = shown.components(separatedBy: "\n")
                            guard lines.indices.contains(i) else { return }
                            lines[i] = newLine
                            store(lines.joined(separator: "\n"))
                        })
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceSunken))
                Text("Drag a chord to move it. Click a chord to change it, or in the words to add one.")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    /// The slide's chords in the playing key.
    private var shown: String {
        (slide.chords ?? "").components(separatedBy: "\n")
            .map { Transpose.line($0, from: from, to: shownKey, numbers: false) }
            .joined(separator: "\n")
    }

    /// Saves edits made in the playing key back in the chart's key.
    private func store(_ text: String) {
        slide.chords = text.components(separatedBy: "\n")
            .map { Transpose.line($0, from: shownKey, to: from, numbers: false) }
            .joined(separator: "\n")
    }
}

/// From a slide's small chord section to the full chord editor.
struct OpenChordEditorButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Open full editor", systemImage: "arrow.up.left.and.arrow.down.right").font(Signal.sans(11, .medium))
        }
        .buttonStyle(.plain).foregroundStyle(Signal.accent).fixedSize()
        .help("Edit the whole song's chords on a bigger screen")
    }
}

/// One line: lyrics in a fixed-width face so each chord sits over an exact letter. Used by the slide's
/// small chord sheet and the full chord editor.
struct ChordLineEditor: View {
    var line: String
    var size: CGFloat = 17
    /// Chords offered in the popover, one click each.
    var chips: [String] = []
    /// A chord picked to place: a click in the words puts it there without asking.
    var pen: String? = nil
    /// Called when this line is clicked or changed, so its slide becomes the picked one.
    var onTouch: () -> Void = {}
    var onChange: (String) -> Void

    private enum Editing: Equatable { case new(Int), chord(Int) }

    @State private var dragging: Int?
    @State private var dragOffset: CGFloat = 0
    @State private var editing: Editing?
    @State private var draft = ""
    @FocusState private var typing: Bool

    static func charWidth(_ size: CGFloat) -> CGFloat {
        ("M" as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium)]).width
    }

    /// A row for each chord, 0 nearest the words: chords too close to sit side by side stack instead of overlapping.
    static func rows(_ placed: [ChordSheet.Placed], size: CGFloat, charWidth: CGFloat) -> [Int] {
        var ends: [CGFloat] = []
        var out = Array(repeating: 0, count: placed.count)
        let font = NSFont.systemFont(ofSize: size - 2, weight: .heavy)
        for i in placed.indices.sorted(by: { (placed[$0].at, $0) < (placed[$1].at, $1) }) {
            let x = CGFloat(placed[i].at) * charWidth
            let row = ends.firstIndex { $0 <= x } ?? ends.count
            let end = x + (placed[i].chord as NSString).size(withAttributes: [.font: font]).width + 4
            if row == ends.count { ends.append(end) } else { ends[row] = end }
            out[i] = row
        }
        return out
    }

    var body: some View {
        let (text, placed) = ChordSheet.read(line)
        let cw = Self.charWidth(size)
        let rows = Self.rows(placed, size: size, charWidth: cw)
        let rowHeight = size + 6
        let chordHeight = CGFloat((rows.max() ?? 0) + 1) * rowHeight
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(maxWidth: .infinity).frame(height: chordHeight)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { touch($0.x, cw, text, placed) }
                ForEach(Array(placed.enumerated()), id: \.offset) { i, p in
                    Text(p.chord)
                        .font(.system(size: size - 2, weight: .heavy))
                        .foregroundStyle(Signal.accent)
                        .fixedSize()
                        .padding(.horizontal, 3)
                        .background(RoundedRectangle(cornerRadius: Signal.rXS).fill(dragging == i || editing == .chord(i) ? Signal.accentSoft : .clear))
                        .offset(spot(i, p.at, cw, top: chordHeight - CGFloat(rows[i] + 1) * rowHeight))
                        .gesture(DragGesture(minimumDistance: 3)
                            .onChanged { v in dragging = i; dragOffset = v.translation.width }
                            .onEnded { v in
                                let to = column(CGFloat(p.at) * cw + v.translation.width + cw / 2, cw, text)
                                dragging = nil; dragOffset = 0
                                var moved = placed
                                guard moved.indices.contains(i) else { return }
                                moved[i].at = to
                                save(text, moved)
                            })
                        .onTapGesture { onTouch(); draft = p.chord; editing = .chord(i) }
                        .help("Drag to move. Click to change.")
                }
            }
            Text(text.isEmpty ? " " : text)
                .font(.system(size: size, weight: .medium, design: .monospaced))
                .foregroundStyle(Signal.ink)
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { touch($0.x, cw, text, placed) }
        }
        // Where the chord will land.
        .overlay(alignment: .topLeading) {
            if let c = mark(placed, cw, text) {
                Rectangle().fill(Signal.accentStrong).frame(width: 2).offset(x: CGFloat(c) * cw - 1).allowsHitTesting(false)
            }
        }
        // A chord dragged from the full editor's chord bar.
        .dropDestination(for: String.self) { items, point in
            let c = ChordSheet.tidy(items.first ?? "")
            guard !c.isEmpty, c.count <= 12 else { return false }
            put(c, at: column(point.x, cw, text), text, placed)
            return true
        }
        .popover(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
                 attachmentAnchor: .rect(.rect(markRect(placed, cw, text, height: chordHeight))),
                 arrowEdge: .top) {
            chordPopover(text, placed)
        }
    }

    /// The letter under a point. A chord can also go past the last word, or anywhere on a line with no words.
    private func column(_ x: CGFloat, _ cw: CGFloat, _ text: String) -> Int {
        let words = text.reversed().drop { $0 == " " }.count
        return min(max(0, Int((x / cw).rounded(.down))), words == 0 ? 60 : max(text.count, words + 12))
    }

    private func mark(_ placed: [ChordSheet.Placed], _ cw: CGFloat, _ text: String) -> Int? {
        if let d = dragging, placed.indices.contains(d) { return column(CGFloat(placed[d].at) * cw + dragOffset + cw / 2, cw, text) }
        switch editing {
        case .new(let at): return at
        case .chord(let i): return placed.indices.contains(i) ? placed[i].at : nil
        case nil: return nil
        }
    }

    /// Where a chord is drawn, following the pointer while it is dragged.
    private func spot(_ i: Int, _ at: Int, _ cw: CGFloat, top: CGFloat) -> CGSize {
        let moved: CGFloat = dragging == i ? dragOffset : 0
        return CGSize(width: CGFloat(at) * cw - 3 + moved, height: top)
    }

    /// What the popover points at.
    private func markRect(_ placed: [ChordSheet.Placed], _ cw: CGFloat, _ text: String, height: CGFloat) -> CGRect {
        CGRect(x: CGFloat(mark(placed, cw, text) ?? 0) * cw, y: 0, width: cw, height: height)
    }

    private func touch(_ x: CGFloat, _ cw: CGFloat, _ text: String, _ placed: [ChordSheet.Placed]) {
        onTouch()
        let at = column(x, cw, text)
        if let pen { put(pen, at: at, text, placed); return }
        if let i = placed.firstIndex(where: { $0.at == at }) { draft = placed[i].chord; editing = .chord(i) }
        else { draft = ""; editing = .new(at) }
    }

    /// Puts a chord on a letter, in place of one already on it.
    private func put(_ chord: String, at: Int, _ text: String, _ placed: [ChordSheet.Placed]) {
        var all = placed
        if let i = all.firstIndex(where: { $0.at == at }) { all[i].chord = chord } else { all.append(.init(at: at, chord: chord)) }
        save(text, all)
    }

    private func save(_ text: String, _ placed: [ChordSheet.Placed]) {
        onTouch()
        let new = ChordSheet.write(text, placed)
        if new != line { onChange(new) }
    }

    private func chordPopover(_ text: String, _ placed: [ChordSheet.Placed]) -> some View {
        let index: Int? = if case .chord(let i) = editing { i } else { nil }
        return VStack(alignment: .leading, spacing: 10) {
            Caps(index == nil ? "Add a chord" : "Change chord")
            TextField("G, Em7, D/F#", text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($typing)
                .onSubmit { apply(draft, text, placed) }
            if !chips.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(chips, id: \.self) { c in
                        Button { apply(c, text, placed) } label: { ChordChip(chord: c) }.buttonStyle(.plain)
                    }
                }
            }
            HStack {
                Button(index == nil ? "Add" : "Save") { apply(draft, text, placed) }
                    .keyboardShortcut(.defaultAction)
                if let i = index {
                    Button("Delete", role: .destructive) {
                        var rest = placed
                        editing = nil
                        guard rest.indices.contains(i) else { return }
                        rest.remove(at: i)
                        save(text, rest)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 260)
        .onAppear { typing = true }
    }

    private func apply(_ typed: String, _ text: String, _ placed: [ChordSheet.Placed]) {
        let c = ChordSheet.tidy(typed), was = editing
        editing = nil
        guard !c.isEmpty else { return }
        switch was {
        case .new(let at): put(c, at: at, text, placed)
        case .chord(let i):
            guard placed.indices.contains(i) else { return }
            var all = placed
            all[i].chord = c
            save(text, all)
        case nil: break
        }
    }
}

/// A chord as a small button face.
struct ChordChip: View {
    var chord: String
    var on = false
    var body: some View {
        Text(chord)
            .font(.system(size: 13, weight: .bold)).lineLimit(1)
            .foregroundStyle(on ? Signal.onAction : Signal.accent)
            .padding(.horizontal, 8).frame(minWidth: 40, minHeight: 26)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(on ? Signal.action : Signal.surfaceRaised))
            .contentShape(Rectangle())
    }
}
