import SwiftUI

/// The full chord editor: the song's slides down the left, where the service list sits, and the whole song as
/// one chord sheet in the middle. Opened from Edit chords on a song's right-click menu, or from the small chord
/// section of the slide editor. Changes save as they are made; Done goes back to where it was opened.
struct ChordScreen: View {
    var presentationID: UUID
    @Bindable var ui = UIState.shared
    var store = Store.shared
    @State private var groupID: UUID?
    @State private var slideID: UUID?
    /// The chord picked in the chord bar: each click in the words places it.
    @State private var pen: String?
    @State private var otherChord = ""
    /// The slide being edited as plain text.
    @State private var textSlide: UUID?
    @State private var note: String?
    @State private var undoStack: [Presentation] = []
    @State private var redoStack: [Presentation] = []
    @State private var lastTyped = Date.distantPast
    @State private var hooksID = UUID()
    /// The slide was picked by clicking in the sheet, which is already in view: don't scroll it.
    @State private var pickedInSheet = false
    @AppStorage("chordSheetSize") private var wantedSize = 20.0

    private var p: Presentation { store.presentation(presentationID) ?? Presentation(id: presentationID, name: "") }
    private var key: String? { p.playKey ?? p.chartKey }

    var body: some View {
        HSplitView {
            slides
                .frame(minWidth: SidebarWidth.minimum, idealWidth: SidebarWidth.opening, maxWidth: 420)
                .layoutPriority(0)
            VStack(spacing: 0) {
                header
                Hairline()
                chordBar
                Hairline()
                sheet
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            .background(Signal.bg)
            .layoutPriority(1)
            Group {
                if ui.mode == .program { ProgrammerInspector() } else { Inspector() }
            }
            .frame(minWidth: 260, idealWidth: 320, maxWidth: .infinity)
            .layoutPriority(0)
        }
        .onAppear {
            // Start on the slide the operator was on.
            let all = p.groups.flatMap { g in g.slides.map { (group: g.id, slide: $0.id) } }
            let wanted = [ui.selectedSlideID, EditorMemory.slide[presentationID]].compactMap { $0 }
                .first { id in all.contains { $0.slide == id } }
            let start = all.first { $0.slide == wanted } ?? all.first
            groupID = start?.group; slideID = start?.slide
            let hooks = EditorHooks.shared
            hooks.take(hooksID)
            hooks.undo = undo
            hooks.redo = redo
        }
        .onDisappear { EditorHooks.shared.clear(hooksID) }
        .onChange(of: slideID) { _, id in
            guard let id else { return }
            ui.selectedSlideID = id
            EditorMemory.slide[presentationID] = id
        }
    }

    // MARK: Changes

    /// Every change goes through here, so each is one undo step. A run of typing is one step together.
    private func change(typing: Bool = false, _ body: (inout Presentation) -> Void) {
        guard let old = store.presentation(presentationID) else { return }
        var new = old
        body(&new)
        guard new != old else { return }
        if !(typing && Date().timeIntervalSince(lastTyped) < 0.8) { remember(old) }
        lastTyped = typing ? Date() : .distantPast
        store.update(new)
    }

    private func remember(_ old: Presentation) {
        undoStack.append(old)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack = []
    }

    private func undo() {
        guard let now = store.presentation(presentationID), let prev = undoStack.popLast() else { return }
        redoStack.append(now)
        lastTyped = .distantPast
        store.update(prev)
        keepSlide()
    }

    private func redo() {
        guard let now = store.presentation(presentationID), let next = redoStack.popLast() else { return }
        undoStack.append(now)
        lastTyped = .distantPast
        store.update(next)
        keepSlide()
    }

    private func keepSlide() {
        guard !p.groups.contains(where: { $0.slides.contains { $0.id == slideID } }) else { return }
        let g = p.groups.first { !$0.slides.isEmpty }
        groupID = g?.id; slideID = g?.slides.first?.id
    }

    // MARK: Slides

    private var slides: some View {
        VStack(spacing: 0) {
            HStack {
                Caps("Slides")
                Spacer()
                let all = p.groups.flatMap(\.slides)
                Text("\(all.filter { $0.chords != nil }.count) of \(all.count) with chords").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(Signal.surfaceHeader)
            SlideThumbRail(presentation: Binding(get: { p }, set: { v in change { $0 = v } }),
                           groupID: $groupID, slideID: $slideID, theme: store.theme(for: p), marksChords: true)
        }
        .background(Signal.surface)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Caps("Chords")
                Text(p.name).font(Signal.subheading).lineLimit(1)
            }
            keyMenu
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Image(systemName: "textformat.size.smaller").font(.system(size: 11))
                Slider(value: $wantedSize, in: 14...32).frame(width: 90).controlSize(.mini)
                Image(systemName: "textformat.size.larger").font(.system(size: 13))
            }
            .foregroundStyle(Signal.inkSubtle).help("Size of the words here. A long line shrinks to fit.")
            HStack(spacing: 0) {
                Button(action: undo) { Image(systemName: "arrow.uturn.backward").frame(width: 26, height: 22) }
                    .disabled(undoStack.isEmpty).help("Undo (Command-Z)")
                Button(action: redo) { Image(systemName: "arrow.uturn.forward").frame(width: 26, height: 22) }
                    .disabled(redoStack.isEmpty).help("Redo (Shift-Command-Z)")
            }
            .buttonStyle(.plain).foregroundStyle(Signal.inkMuted)
            Menu {
                Button("Add from a chart file…", action: importChart)
                Button("Remove every chord", role: .destructive) { change { q in q.groups.map(\.id).forEach { ChordSheet.clear(group: $0, in: &q) } } }
                    .disabled(!p.groups.contains { $0.slides.contains { $0.chords != nil } })
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Bring in a chord chart, or remove every chord")
            PillButton(title: "Done", prominent: true) { ui.closeChords() }
                .help("Close the chord editor. Your changes are already saved.")
        }
        .padding(.horizontal, 16).frame(height: 56)
        .background(Signal.surface)
    }

    private var keyMenu: some View {
        Menu {
            Section("Play in (moves every chord)") {
                ForEach(ChordSheet.keys(for: p), id: \.self) { k in
                    Button { change { ChordSheet.play(in: k, &$0) } } label: {
                        if k == key { Label(k, systemImage: "checkmark") } else { Text(k) }
                    }
                }
            }
            if key != nil {
                Menu("The key is wrong") {
                    Text("Changes the key's name. The chords stay as they are.")
                    ForEach(Transpose.keys, id: \.self) { k in Button(k) { change { ChordSheet.call(k, &$0) } } }
                    Divider()
                    ForEach(Transpose.keys, id: \.self) { k in Button(k + "m") { change { ChordSheet.call(k + "m", &$0) } } }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(key.map { "Key \($0)" } ?? "Choose a key").font(Signal.sans(13, .semibold))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Signal.accent)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("The key the band plays in")
    }

    private func importChart() {
        guard let url = ChordCharts.pick(), let old = store.presentation(presentationID) else { return }
        do { note = try ChordCharts.attach(url, to: old).message } catch { note = error.localizedDescription }
        if store.presentation(presentationID) != old { remember(old) }
    }

    // MARK: Chord bar

    private var chordBar: some View {
        let inKey = key.map(ChordSheet.inKey) ?? []
        let used = ChordSheet.used(in: p).filter { !inKey.contains($0) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(inKey, id: \.self, content: penChip)
                        if !used.isEmpty {
                            if !inKey.isEmpty { Hairline(vertical: true).frame(height: 18) }
                            ForEach(used, id: \.self, content: penChip)
                        }
                        // One typed by hand, not in the lists yet.
                        if let pen, !inKey.contains(pen), !used.contains(pen) { penChip(pen) }
                    }
                }
                TextField("Other chord", text: $otherChord)
                    .textFieldStyle(.roundedBorder).frame(width: 110)
                    .onSubmit {
                        let c = ChordSheet.tidy(otherChord)
                        if !c.isEmpty { pen = c }
                        otherChord = ""
                    }
                    .help("Type any chord and press Return to pick it")
            }
            Text(hint).font(Signal.sans(11)).foregroundStyle(pen == nil ? Signal.inkSubtle : Signal.accent)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Signal.surface)
    }

    private var hint: String {
        if let pen { return "Click the words where \(pen) goes. Click \(pen) again up here when you're finished with it." }
        return "Click the words to add a chord, or click a chord to change it. Drag a chord to move it. Pick a chord up here to place it many times, or drag it onto the words."
    }

    private func penChip(_ c: String) -> some View {
        ChordChip(chord: c, on: pen == c)
            .onTapGesture { pen = pen == c ? nil : c }
            .draggable(c)
    }

    // MARK: Sheet

    private var sheet: some View {
        GeometryReader { geo in
            let size = fittedSize(geo.size.width - 100)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if let note {
                            HStack {
                                Text(note).font(Signal.bodySm).foregroundStyle(Signal.inkMuted)
                                Spacer()
                                Button("OK") { self.note = nil }.controlSize(.small)
                            }
                            .padding(10).background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
                        }
                        ForEach(p.groups) { g in
                            sectionHeader(g).padding(.top, 10)
                            ForEach(Array(g.slides.enumerated()), id: \.element.id) { i, s in
                                card(s, n: i + 1, in: g, size: size).id(s.id)
                            }
                        }
                        if p.groups.allSatisfy(\.slides.isEmpty) {
                            Text("This song has no slides yet. Add its words first, then its chords.")
                                .font(Signal.body).foregroundStyle(Signal.inkMuted)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: slideID, initial: true) { _, id in
                    if pickedInSheet { pickedInSheet = false; return }
                    guard let id else { return }
                    // After the sheet has laid out, or the first scroll goes nowhere.
                    DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
        }
    }

    /// The chosen size, or the largest at which the song's longest line fits.
    private func fittedSize(_ width: CGFloat) -> CGFloat {
        let longest = p.groups.flatMap(\.slides).flatMap { ChordSheet.marked($0).components(separatedBy: "\n") }
            .map { ChordChart.stripChords($0).count }.max() ?? 0
        let fits = width / (CGFloat(max(longest, 1) + 2) * ChordLineEditor.charWidth(100) / 100)
        return min(CGFloat(wantedSize), max(11, fits.rounded(.down)))
    }

    private func sectionHeader(_ g: SlideGroup) -> some View {
        let has = g.slides.contains { $0.chords != nil }
        let others = p.groups.filter { $0.id != g.id }
        let alike = others.filter { Self.base($0.name) == Self.base(g.name) }
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(g.color.color).frame(width: 10, height: 10)
            Caps(g.name, color: Signal.inkMuted)
            Spacer()
            if has {
                Menu("Copy chords to") {
                    if alike.count > 1 {
                        Button("Every other \(Self.base(g.name))") { change { q in alike.forEach { ChordSheet.copy(from: g.id, to: $0.id, in: &q) } } }
                        Divider()
                    }
                    ForEach(others) { o in Button(o.name) { change { ChordSheet.copy(from: g.id, to: o.id, in: &$0) } } }
                }
                .disabled(others.isEmpty)
                .help("Puts these chords over another section's words, word for word, in place of any it has")
                Button("Clear") { change { ChordSheet.clear(group: g.id, in: &$0) } }
                    .help("Remove this section's chords")
            }
        }
        .menuStyle(.borderlessButton).buttonStyle(.link).font(Signal.sans(11)).fixedSize(horizontal: false, vertical: true)
    }

    /// "Verse 2" is a Verse.
    static func base(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces.union(.decimalDigits))
    }

    private func card(_ s: Slide, n: Int, in g: SlideGroup, size: CGFloat) -> some View {
        let on = s.id == slideID
        let shown = ChordSheet.shown(s, in: p)
        return VStack(alignment: .leading, spacing: 10) {
            if ChordSheet.wordsChanged(s) {
                HStack(spacing: 8) {
                    Text("This slide's words changed after its chords were made. The stage still shows these older words.")
                        .font(Signal.sans(11)).foregroundStyle(Signal.warning)
                    Button("Use the slide's words") { pick(s, g); change { ChordSheet.useSlideWords(s.id, in: &$0) } }.controlSize(.small)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Text("\(n)").font(Signal.mono(11, .semibold)).foregroundStyle(on ? Signal.accent : Signal.inkSubtle).frame(width: 18, alignment: .trailing)
                if textSlide == s.id {
                    VStack(alignment: .leading, spacing: 6) {
                        TextEditor(text: Binding(get: { shown }, set: { v in change(typing: true) { ChordSheet.set(v, on: s.id, in: &$0) } }))
                            .font(Signal.mono(size * 0.85))
                            .frame(minHeight: 90)
                            .scrollContentBackground(.hidden)
                            .padding(6).background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
                        Text("Put a chord in brackets right before the syllable it lands on, like [G]this.")
                            .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                    }
                } else {
                    VStack(alignment: .leading, spacing: size * 0.6) {
                        ForEach(Array(shown.components(separatedBy: "\n").enumerated()), id: \.offset) { i, line in
                            ChordLineEditor(line: line, size: size, chips: key.map(ChordSheet.inKey) ?? [], pen: pen,
                                            onTouch: { pick(s, g) },
                                            onChange: { new in setLine(i, of: s.id, to: new) })
                        }
                    }
                }
                Button { pick(s, g); textSlide = textSlide == s.id ? nil : s.id } label: {
                    Image(systemName: textSlide == s.id ? "checkmark" : "character.cursor.ibeam").font(.system(size: 11)).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Signal.inkSubtle)
                .help(textSlide == s.id ? "Back to the chord sheet" : "Edit this slide's chords as text")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(on ? Signal.accent.opacity(0.7) : Signal.line, lineWidth: 1).allowsHitTesting(false))
        .opacity(s.enabled ? 1 : 0.55)
    }

    private func pick(_ s: Slide, _ g: SlideGroup) {
        guard slideID != s.id else { return }
        pickedInSheet = true
        groupID = g.id; slideID = s.id
    }

    private func setLine(_ i: Int, of slide: UUID, to new: String) {
        change { q in
            guard let s = q.groups.flatMap(\.slides).first(where: { $0.id == slide }) else { return }
            var lines = ChordSheet.shown(s, in: q).components(separatedBy: "\n")
            guard lines.indices.contains(i) else { return }
            lines[i] = new
            ChordSheet.set(lines.joined(separator: "\n"), on: slide, in: &q)
        }
    }
}
