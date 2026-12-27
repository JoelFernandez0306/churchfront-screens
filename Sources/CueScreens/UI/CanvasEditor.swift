import AppKit
import SwiftUI

// The slide editor's canvas: click to select, drag to move, handles to
// size, snapping guides, multi-select, arrow keys, delete, copy and paste,
// double-click to type on the slide. Everything is in canvas points.

/// Copied objects, for pasting onto any slide. The pasteboard also gets their words as plain text.
@MainActor
enum ElementClipboard {
    static var elements: [SlideElement] = []
    static var changeCount = -1

    static func copy(_ es: [SlideElement]) {
        elements = es
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(es.filter { $0.kind == .text }.map(\.text).joined(separator: "\n"), forType: .string)
        changeCount = pb.changeCount
    }

    /// What a paste should add: our objects if the pasteboard is still ours, else its text as a new text box.
    static func pasted() -> [SlideElement] {
        let pb = NSPasteboard.general
        if pb.changeCount == changeCount, !elements.isEmpty {
            return elements.map { var e = $0; e.id = UUID(); e.box.x += 30; e.box.y += 30; return e }
        }
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [SlideElement(text: s, box: Box(x: 260, y: 340, w: 1400, h: 400))]
        }
        return []
    }
}

/// Moves and sizes for a set of objects: align, distribute, order.
enum Arrange {
    enum Edge { case left, hCenter, right, top, vCenter, bottom }

    /// Aligns the chosen objects to each other, or to the canvas when there is only one.
    static func align(_ es: inout [SlideElement], ids: Set<UUID>, to edge: Edge) {
        let chosen = es.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let bounds = chosen.count == 1 ? CGRect(origin: .zero, size: canvasSize) : chosen.map(\.box.rect).reduce(chosen[0].box.rect) { $0.union($1) }
        for i in es.indices where ids.contains(es[i].id) && !es[i].locked {
            var b = es[i].box
            switch edge {
            case .left: b.x = bounds.minX
            case .hCenter: b.x = bounds.midX - b.w / 2
            case .right: b.x = bounds.maxX - b.w
            case .top: b.y = bounds.minY
            case .vCenter: b.y = bounds.midY - b.h / 2
            case .bottom: b.y = bounds.maxY - b.h
            }
            es[i].box = b.rounded
        }
    }

    /// Even gaps between three or more objects, across or down.
    static func distribute(_ es: inout [SlideElement], ids: Set<UUID>, across: Bool) {
        let idx = es.indices.filter { ids.contains(es[$0].id) }
            .sorted { across ? es[$0].box.x < es[$1].box.x : es[$0].box.y < es[$1].box.y }
        guard idx.count >= 3 else { return }
        let first = es[idx.first!].box, last = es[idx.last!].box
        let span = across ? (last.x + last.w) - first.x : (last.y + last.h) - first.y
        let total = idx.reduce(0.0) { $0 + (across ? es[$1].box.w : es[$1].box.h) }
        let gap = (span - total) / Double(idx.count - 1)
        var at = across ? first.x : first.y
        for i in idx {
            if across { es[i].box.x = at.rounded(); at += es[i].box.w + gap } else { es[i].box.y = at.rounded(); at += es[i].box.h + gap }
        }
    }

    enum Order { case front, forward, backward, back }
    static func order(_ es: inout [SlideElement], ids: Set<UUID>, _ o: Order) {
        let moving = es.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        switch o {
        case .front: es.removeAll { ids.contains($0.id) }; es.append(contentsOf: moving)
        case .back: es.removeAll { ids.contains($0.id) }; es.insert(contentsOf: moving, at: 0)
        case .forward:
            for i in es.indices.reversed() where ids.contains(es[i].id) && i + 1 < es.count && !ids.contains(es[i + 1].id) { es.swapAt(i, i + 1) }
        case .backward:
            for i in es.indices where ids.contains(es[i].id) && i > 0 && !ids.contains(es[i - 1].id) { es.swapAt(i, i - 1) }
        }
    }
}

extension Box {
    var rounded: Box { Box(x: x.rounded(), y: y.rounded(), w: w.rounded(), h: h.rounded()) }
}

/// Snapping a moving or sizing box to the canvas and to the other objects.
struct Snapper {
    var xs: [Double]
    var ys: [Double]

    init(others: [Box]) {
        var xs: [Double] = [0, canvasSize.width / 2, canvasSize.width, Box.safe.x, Box.safe.x + Box.safe.w]
        var ys: [Double] = [0, canvasSize.height / 2, canvasSize.height, Box.safe.y, Box.safe.y + Box.safe.h]
        for b in others { xs += [b.x, b.x + b.w / 2, b.x + b.w]; ys += [b.y, b.y + b.h / 2, b.y + b.h] }
        self.xs = xs; self.ys = ys
    }

    /// The nudge that lands the nearest of `edges` on a guide within `within`, and the guide.
    static func nearest(_ edges: [Double], _ guides: [Double], within: Double) -> (delta: Double, guide: Double)? {
        var best: (Double, Double)?
        for e in edges { for g in guides { let d = g - e; if abs(d) <= within, abs(d) < abs(best?.0 ?? .infinity) { best = (d, g) } } }
        return best.map { (delta: $0.0, guide: $0.1) }
    }
}

struct SlideCanvasEditor: View {
    @Binding var slide: Slide
    var theme: Theme
    @Binding var selection: Set<UUID>
    /// When set, the words play their build from then (Preview).
    var previewStart: Date? = nil
    var snapping = true
    /// A grid every 120 points, the middle and the 5% safe area.
    var guides = false
    /// Opens Edit media for a picture or video on the slide: an object's id, or nil for the slide's own background.
    var onEditMedia: ((UUID?) -> Void)? = nil

    @State private var dragStart: [UUID: Box] = [:]
    /// The slide as it looks while something is dragged. Saved once, when the drag ends: every save redraws the
    /// app and its screens, which made the box lag behind the pointer.
    @State private var draft: Slide?
    /// The box was already the only one picked when this press began, so a plain click types into it.
    @State private var pressedPicked = false
    @State private var pressMoved = false
    @State private var guidesX: [Double] = []
    @State private var guidesY: [Double] = []
    @State private var editingText: UUID?
    @State private var marquee: CGRect?
    /// A picture, video or command is held over the slide.
    @State private var dropping = false
    @State private var inlineSelection = NSRange(location: 0, length: 0)
    @State private var keyMonitor: Any?
    /// The monitor calls through this, refreshed on every pass, so it always acts on the slide on screen.
    @State private var keys = KeyRelay()
    @FocusState private var textFocused: Bool

    /// Where an object is drawn: text that follows the theme sits in the theme's box.
    private func box(_ e: SlideElement) -> Box { (e.kind == .text && e.box == .safe) ? theme.textBox : e.box }

    private var shown: Slide { draft ?? slide }

    /// Saves what the drag did: only the dragged objects' boxes (and how a stretched picture fills its own).
    private func commitDrag() {
        guard let d = draft else { return }
        var s = slide
        for i in s.elements.indices where dragStart[s.elements[i].id] != nil {
            guard let e = d.elements.first(where: { $0.id == s.elements[i].id }) else { continue }
            s.elements[i].box = e.box
            s.elements[i].media = e.media
        }
        draft = nil
        if s != slide { slide = s }
    }

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / canvasSize.width, geo.size.height / canvasSize.height)
            let w = canvasSize.width * s, h = canvasSize.height * s
            ZStack(alignment: .topLeading) {
                CanvasFit(transparent: true) {
                    SlideCanvas(slide: shown, theme: theme, showsSlideMedia: true).environment(\.buildStart, previewStart)
                }
                .frame(width: w, height: h)
                .allowsHitTesting(false)

                if guides {
                    Canvas { ctx, _ in
                        var g = Path()
                        for x in stride(from: 120.0, to: canvasSize.width, by: 120) { g.move(to: CGPoint(x: x * s, y: 0)); g.addLine(to: CGPoint(x: x * s, y: h)) }
                        for y in stride(from: 120.0, to: canvasSize.height, by: 120) { g.move(to: CGPoint(x: 0, y: y * s)); g.addLine(to: CGPoint(x: w, y: y * s)) }
                        ctx.stroke(g, with: .color(.white.opacity(0.12)), lineWidth: 0.5)
                        var mid = Path()
                        mid.move(to: CGPoint(x: w / 2, y: 0)); mid.addLine(to: CGPoint(x: w / 2, y: h))
                        mid.move(to: CGPoint(x: 0, y: h / 2)); mid.addLine(to: CGPoint(x: w, y: h / 2))
                        ctx.stroke(mid, with: .color(.cyan.opacity(0.45)), lineWidth: 0.75)
                        ctx.stroke(Path(CGRect(x: w * 0.05, y: h * 0.05, width: w * 0.9, height: h * 0.9)), with: .color(.green.opacity(0.5)),
                                   style: StrokeStyle(lineWidth: 0.75, dash: [5, 4]))
                    }
                    .frame(width: w, height: h)
                    .allowsHitTesting(false)
                }

                // Clicking the empty canvas clears the selection, or drags a box to select.
                Color.white.opacity(0.001)
                    .frame(width: w, height: h)
                    .contextMenu { backgroundMenu }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            commitText(); releaseFields()
                            let r = CGRect(x: min(v.startLocation.x, v.location.x) / s, y: min(v.startLocation.y, v.location.y) / s,
                                           width: abs(v.location.x - v.startLocation.x) / s, height: abs(v.location.y - v.startLocation.y) / s)
                            marquee = r.width + r.height > 4 / s ? r : nil
                        }
                        .onEnded { _ in
                            if let m = marquee {
                                let hit = Set(slide.elements.filter { $0.opacity > 0.001 && box($0).rect.intersects(m) }.map(\.id))
                                selection = NSEvent.modifierFlags.contains(.shift) ? selection.union(hit) : hit
                            } else if !NSEvent.modifierFlags.contains(.shift) {
                                selection = []
                            }
                            marquee = nil
                        })

                // Each object's hit area, top object last so it wins.
                ForEach(shown.elements.filter { $0.opacity > 0.001 }) { e in
                    let b = box(e)
                    Rectangle().fill(Color.white.opacity(0.001))
                        .frame(width: max(8, b.w * s), height: max(8, b.h * s))
                        .rotationEffect(.degrees(e.rotation))
                        // Gestures before.position, or each one covers the whole slide.
                        .gesture(moveGesture(e.id, scale: s))
                        .contextMenu { contextMenu(for: e.id) }
                        .onHover { inside in if inside, !e.locked { NSCursor.openHand.set() } else { NSCursor.arrow.set() } }
                        .position(x: (b.x + b.w / 2) * s, y: (b.y + b.h / 2) * s)
                }

                // A build mark on every box that builds, so builds can be found without opening anything.
                ForEach(shown.elements.filter { $0.kind == .text && $0.textStyle(theme.text).animation != nil }) { e in
                    let b = box(e)
                    Label("Build", systemImage: "sparkles").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3).background(Capsule().fill(Signal.accent))
                        .fixedSize()
                        .position(x: b.x * s + 30, y: b.y * s + 12)
                        .allowsHitTesting(false)
                        .opacity(previewStart == nil ? 1 : 0)
                }

                // Selection outlines and handles.
                ForEach(shown.elements.filter { selection.contains($0.id) }) { e in
                    let b = box(e)
                    if selection.count == 1, !e.locked, editingText != e.id {
                        AdjustBox(box: b, scale: CGSize(width: s, height: s), area: CGSize(width: w, height: h), rotation: e.rotation,
                                  rules: { _ in sizeRules(e, scale: s) },
                                  onResize: { size(e.id, to: $0) },
                                  onEnd: { commitDrag(); dragStart = [:]; guidesX = []; guidesY = [] })
                    } else {
                        Rectangle()
                            .stroke(e.locked ? Color.orange : Signal.accent, style: StrokeStyle(lineWidth: 1.5, dash: e.locked ? [4, 3] : []))
                            .frame(width: b.w * s, height: b.h * s)
                            .rotationEffect(.degrees(e.rotation))
                            .position(x: (b.x + b.w / 2) * s, y: (b.y + b.h / 2) * s)
                            .allowsHitTesting(false)
                    }
                }

                // Typing on the slide.
                if let id = editingText, let i = slide.elements.firstIndex(where: { $0.id == id }) {
                    let e = slide.elements[i], b = box(e), st = e.textStyle(theme.text)
                    RichTextEditor(text: $slide.elements.byID(e).text, spans: $slide.elements.byID(e).spans, selection: $inlineSelection,
                                   fontName: st.font, fontSize: max(8, st.size * s), textColor: NSColor(st.color.color),
                                   centered: st.hAlign == .center,
                                   weight: st.weight, italic: st.italic,
                                   align: st.hAlign == .center ? .center : (st.hAlign == .trailing ? .right : .left),
                                   lineSpacing: st.lineSpacing * s, vAlign: st.vAlign, autoFocus: true,
                                   onEnd: { commitText() })
                        .background(Color.black.opacity(0.88))
                        .overlay(Rectangle().stroke(Signal.accent, lineWidth: 2))
                        .frame(width: max(120, b.w * s), height: max(40, b.h * s))
                        .position(x: (b.x + b.w / 2) * s, y: (b.y + b.h / 2) * s)
                        .focused($textFocused)
                        .onExitCommand { commitText() }
                }

                // Guides while moving, and the selecting box.
                SnapGuides(xs: guidesX, ys: guidesY, scale: CGSize(width: s, height: s), area: CGSize(width: w, height: h))
                if let m = marquee {
                    Rectangle().fill(Signal.accent.opacity(0.12)).overlay(Rectangle().stroke(Signal.accent, lineWidth: 1))
                        .frame(width: m.width * s, height: m.height * s).position(x: m.midX * s, y: m.midY * s).allowsHitTesting(false)
                }
            }
            .frame(width: w, height: h)
            // A picture or video dropped from Finder or the media bin becomes an object where it lands.
            .dropDestination(for: SlideCommand.self) { items, at in
                let ids = Self.place(items, at: CGPoint(x: at.x / s, y: at.y / s), in: &slide)
                guard !ids.isEmpty || items.contains(where: { $0.media?.kind == .audio || !$0.actions.isEmpty }) else { return false }
                if !ids.isEmpty { selection = Set(ids) }
                Store.shared.addToMediaBin(items.compactMap(\.media))
                return true
            } isTargeted: { dropping = $0 }
            .overlay { if dropping { Rectangle().stroke(Signal.accent, lineWidth: 3).allowsHitTesting(false) } }
            .coordinateSpace(name: "slideCanvas")
            .clipped()
            .frame(width: geo.size.width, height: geo.size.height)
            // Keys come from a window key monitor, not SwiftUI focus. A focusable canvas swallowed the
            // second click on a picked box, so click-to-type never started.
            .onAppear { installKeys() }
            .onDisappear { if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil } }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .onChange(of: slide.id) { _, _ in editingText = nil; draft = nil; dragStart = [:]; guidesX = []; guidesY = [] }
        .onChange(of: selection) { _, sel in if let id = editingText, !sel.contains(id) { editingText = nil } }
        .background { let _ = (keys.handler = handleKey); Color.clear }
    }

    /// Adds dropped items to a slide: each picture or video becomes a media object centred on the drop
    /// point (kept on the canvas), a sound becomes the slide's audio, and actions are added once.
    /// Returns the new objects' ids.
    @MainActor static func place(_ items: [SlideCommand], at point: CGPoint, in slide: inout Slide) -> [UUID] {
        var ids: [UUID] = []
        for item in items {
            if let m = item.media, m.kind == .image || m.kind == .video {
                var c = m
                c.id = UUID()
                var e = PlacedMedia.element(for: c)
                // Several files at once fan out a little so none hides another.
                let shift = Double(ids.count) * 40
                e.box.x = min(max(0, Double(point.x) - e.box.w / 2 + shift), canvasSize.width - e.box.w)
                e.box.y = min(max(0, Double(point.y) - e.box.h / 2 + shift), canvasSize.height - e.box.h)
                slide.elements.append(e)
                ids.append(e.id)
            } else if let m = item.media, m.kind == .audio {
                var c = m
                c.id = UUID()
                slide.audio = c
            }
            for a in item.actions where !slide.actions.contains(a) { slide.actions.append(a) }
        }
        return ids
    }

    // MARK: Gestures

    private func moveGesture(_ id: UUID, scale s: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("slideCanvas"))
            .onChanged { v in
                if editingText != nil, editingText != id { commitText() }
                if dragStart.isEmpty {
                    if editingText == nil { releaseFields() }
                    // The press: pick what moves.
                    pressedPicked = selection == [id] && !NSEvent.modifierFlags.contains(.shift)
                    pressMoved = false
                    if NSEvent.modifierFlags.contains(.shift) {
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                    } else if !selection.contains(id) {
                        selection = [id]
                    }
                    for e in slide.elements where selection.contains(e.id) { dragStart[e.id] = box(e) }
                }
                guard selection.contains(id), abs(v.translation.width) + abs(v.translation.height) > 1 else { return }
                pressMoved = true
                var dx = v.translation.width / s, dy = v.translation.height / s
                // Snap the whole selection's bounds.
                let starts = dragStart.values.map(\.rect)
                guard let first = starts.first else { return }
                let bounds = starts.reduce(first) { $0.union($1) }.offsetBy(dx: dx, dy: dy)
                guidesX = []; guidesY = []
                if snapping && !Snapper.off {
                    let snap = Snapper(others: slide.elements.filter { !selection.contains($0.id) }.map(box))
                    let within = 7 / s
                    if let m = Snapper.nearest([bounds.minX, bounds.midX, bounds.maxX], snap.xs, within: within) { dx += m.delta; guidesX = [m.guide] }
                    if let m = Snapper.nearest([bounds.minY, bounds.midY, bounds.maxY], snap.ys, within: within) { dy += m.delta; guidesY = [m.guide] }
                }
                var d = shown
                for i in d.elements.indices {
                    guard let start = dragStart[d.elements[i].id], !d.elements[i].locked else { continue }
                    d.elements[i].box = Box(x: (start.x + dx).rounded(), y: (start.y + dy).rounded(), w: start.w, h: start.h)
                }
                draft = d
            }
            .onEnded { _ in
                commitDrag()
                dragStart = [:]; guidesX = []; guidesY = []
                // Click a picked text box again (without moving it) to type in it.
                let double = (NSApp.currentEvent?.clickCount ?? 1) >= 2
                if (pressedPicked || double), !pressMoved, let e = slide.elements.first(where: { $0.id == id }), e.kind == .text, !e.locked {
                    editingText = id; textFocused = true
                }
                pressedPicked = false
            }
    }

    /// Pictures and videos size freely like any box; Shift or the lock keeps their shape.
    private func keepsShape(_ e: SlideElement) -> Bool { NSEvent.modifierFlags.contains(.shift) || e.keepsShape }

    private func sizeRules(_ e: SlideElement, scale s: CGFloat) -> BoxHandle.Rules {
        BoxHandle.Rules(keepShape: keepsShape(e),
                        snapper: snapping && !Snapper.off ? Snapper(others: slide.elements.filter { $0.id != e.id }.map(box)) : nil,
                        within: AdjustBox.snapDistance / s, rotation: e.rotation)
    }

    private func size(_ id: UUID, to r: BoxHandle.Result) {
        var d = shown
        guard let i = d.elements.firstIndex(where: { $0.id == id }) else { return }
        if dragStart[id] == nil { dragStart[id] = box(d.elements[i]) }
        // Sized freely, the picture stretches to the box, so the width and height can be set apart.
        if !keepsShape(d.elements[i]), d.elements[i].kind == .media, var m = d.elements[i].media, (m.adjust?.scaling ?? .fill) == .fill {
            var a = m.adjust ?? MediaAdjust(); a.scaling = .stretch; m.adjust = a
            d.elements[i].media = m
        }
        d.elements[i].box = r.box
        guidesX = r.guidesX; guidesY = r.guidesY
        draft = d
    }

    // MARK: Commands

    private var selected: [SlideElement] { slide.elements.filter { selection.contains($0.id) } }

    private func nudge(_ dir: MoveCommandDirection) {
        guard editingText == nil, !selection.isEmpty else { return }
        let step: Double = NSEvent.modifierFlags.contains(.shift) ? 10 : 1
        for i in slide.elements.indices where selection.contains(slide.elements[i].id) && !slide.elements[i].locked {
            var b = box(slide.elements[i])
            switch dir {
            case .left: b.x -= step
            case .right: b.x += step
            case .up: b.y -= step
            case .down: b.y += step
            @unknown default: break
            }
            slide.elements[i].box = b
        }
    }

    private func deleteSelected() {
        guard editingText == nil else { return }
        slide.elements.removeAll { selection.contains($0.id) && !$0.locked }
        selection = selection.filter { id in slide.elements.contains { $0.id == id } }
    }

    private func paste() {
        let new = ElementClipboard.pasted()
        guard !new.isEmpty else { return }
        slide.elements.append(contentsOf: new)
        selection = Set(new.map(\.id))
    }

    /// Arrows nudge, Delete removes, Return types, Esc drops the pick, ⌘C/X/V copy and paste,
    /// whenever objects are picked and nobody is typing in a text field.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keys.window = NSApp.keyWindow
        let relay = keys
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            guard ev.window === relay.window, let h = relay.handler else { return ev }
            return h(ev)
        }
    }

    private func handleKey(_ ev: NSEvent) -> NSEvent? {
        // Typing on the slide: Esc ends it; everything else is the words.
        if let id = editingText {
            if !slide.elements.contains(where: { $0.id == id }) { editingText = nil }
            else if ev.keyCode == 53 { commitText(); return nil }
            else { return ev }
        }
        if NSApp.keyWindow?.firstResponder is NSText { return ev }
        let cmd = ev.modifierFlags.contains(.command)
        if cmd, ev.keyCode == 9 { if ElementClipboard.pasted().isEmpty { return ev }; paste(); return nil }
        if cmd, ev.keyCode == 0 { selection = Set(slide.elements.filter { $0.opacity > 0.001 }.map(\.id)); return nil }
        guard !selection.isEmpty else { return ev }
        switch (ev.keyCode, cmd) {
        case (123, false): nudge(.left); return nil
        case (124, false): nudge(.right); return nil
        case (125, false): nudge(.down); return nil
        case (126, false): nudge(.up); return nil
        case (51, false), (117, false): deleteSelected(); return nil
        case (53, false): selection = []; return nil
        case (36, false), (76, false):
            guard selection.count == 1, let id = selection.first,
                  let e = slide.elements.first(where: { $0.id == id }), e.kind == .text, !e.locked else { return ev }
            editingText = id; textFocused = true; return nil
        case (8, true): ElementClipboard.copy(selected); return nil
        case (7, true): ElementClipboard.copy(selected); deleteSelected(); return nil
        case (2, true): duplicateSelected(); return nil
        default: return ev
        }
    }

    private func duplicateSelected() {
        let copies = slide.elements.filter { selection.contains($0.id) }.map { e -> SlideElement in var c = e; c.id = UUID(); c.box.x += 30; c.box.y += 30; return c }
        guard !copies.isEmpty else { return }
        slide.elements.append(contentsOf: copies); selection = Set(copies.map(\.id))
    }

    /// A click on the slide takes the keyboard back from the name, notes or chords field, so Delete,
    /// arrows and Return act on what is picked rather than typing into that field.
    private func releaseFields() {
        if let w = NSApp.keyWindow, w.firstResponder is NSText { w.makeFirstResponder(nil) }
    }

    private func commitText() {
        editingText = nil
        textFocused = false
    }

    /// Right-click on the slide itself: its full-screen picture or video (dropped on it in Show mode).
    @ViewBuilder private var backgroundMenu: some View {
        if let m = slide.media, m.kind == .image || m.kind == .video {
            let what = m.kind == .video ? "video" : "picture"
            if let onEditMedia { Button("Edit \(what)…") { onEditMedia(nil) } }
            Button("Make the \(what) movable") { if let id = Self.detachBackground(&slide) { selection = [id] } }
                .help("Turns it into an object on the slide, so it can be moved and sized by its handles")
            Button("Remove the \(what)", role: .destructive) { slide.media = nil }
        }
    }

    /// Moves the slide's full-screen picture or video onto the slide as an object filling the canvas, so it can be
    /// moved and sized like any other. Returns the new object's id.
    static func detachBackground(_ slide: inout Slide) -> UUID? {
        guard var m = slide.media, m.kind == .image || m.kind == .video else { return nil }
        m.id = UUID()
        let e = SlideElement(kind: .media, box: .full, media: m)
        slide.elements.insert(e, at: 0)       // behind the words, as it was
        slide.media = nil
        return e.id
    }

    @ViewBuilder private func contextMenu(for id: UUID) -> some View {
        let ids = selection.contains(id) ? selection : [id]
        if let onEditMedia, let m = slide.elements.first(where: { $0.id == id })?.media, m.kind == .image || m.kind == .video {
            Button(m.kind == .video ? "Edit video…" : "Edit picture…") { selection = [id]; onEditMedia(id) }
            Divider()
        }
        Button("Copy") { ElementClipboard.copy(slide.elements.filter { ids.contains($0.id) }) }
        Button("Duplicate") {
            let copies = slide.elements.filter { ids.contains($0.id) }.map { e -> SlideElement in var c = e; c.id = UUID(); c.box.x += 30; c.box.y += 30; return c }
            slide.elements.append(contentsOf: copies); selection = Set(copies.map(\.id))
        }
        Divider()
        Button("Bring to front") { Arrange.order(&slide.elements, ids: ids, .front) }
        Button("Bring forward") { Arrange.order(&slide.elements, ids: ids, .forward) }
        Button("Send backward") { Arrange.order(&slide.elements, ids: ids, .backward) }
        Button("Send to back") { Arrange.order(&slide.elements, ids: ids, .back) }
        Divider()
        let locked = slide.elements.filter { ids.contains($0.id) }.allSatisfy(\.locked)
        Button(locked ? "Unlock" : "Lock") { for i in slide.elements.indices where ids.contains(slide.elements[i].id) { slide.elements[i].locked = !locked } }
        Button("Delete", role: .destructive) { slide.elements.removeAll { ids.contains($0.id) }; selection.subtract(ids) }
    }
}

/// Lets a long-lived key monitor reach the editor as it is now, not as it was when the monitor was made.
final class KeyRelay {
    var handler: ((NSEvent) -> NSEvent?)?
    weak var window: NSWindow?
}
