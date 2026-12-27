import SwiftUI
import UniformTypeIdentifiers

/// Dragging slides in the editor: any slide to any place, in its own section or another. The grid's drag
/// (`SlideReorder`) keeps a song's sections whole; here, taking a section apart is the point.
@Observable @MainActor
final class EditorSlideDrag {
    static let shared = EditorSlideDrag()

    /// Where a slide would land: in a section, before one of its slides or (nil) at its end.
    struct Place: Equatable {
        var group: UUID
        var before: UUID?
    }

    private(set) var source: UUID?
    var target: Place?

    @ObservationIgnored fileprivate let scrollers = NSHashTable<NSView>.weakObjects()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var released = 0

    func begin(_ slide: UUID) {
        source = slide; target = nil; released = 0
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in MainActor.assumeIsolated { EditorSlideDrag.shared.tick() } }
        // Common modes: a drag runs the main loop in event tracking.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func end() {
        source = nil; target = nil
        timer?.invalidate(); timer = nil
    }

    private func tick() {
        // Let go outside any place: SwiftUI doesn't say so. The wait leaves a real drop time to arrive.
        if NSEvent.pressedMouseButtons & 1 == 0 {
            released += 1
            if released > 30 { end() }
            return
        }
        released = 0
        for v in scrollers.allObjects { scroll(v) }
    }

    /// Scrolls a list while the pointer is held near its edge, faster the closer it is, so a slide can go further
    /// than what is in view.
    private func scroll(_ v: NSView) {
        guard let sv = v.enclosingScrollView, let window = sv.window, let doc = sv.documentView else { return }
        let clip = sv.contentView, b = clip.bounds
        let at = clip.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard b.insetBy(dx: -10, dy: -10).contains(at) else { return }
        var to = b.origin
        to.x += Self.step(at.x - b.minX, length: b.width)
        to.y += Self.step(at.y - b.minY, length: b.height)
        to.x = min(max(0, to.x), max(0, doc.frame.width - b.width))
        to.y = min(max(0, to.y), max(0, doc.frame.height - b.height))
        guard to != b.origin else { return }
        clip.scroll(to: to)
        sv.reflectScrolledClipView(clip)
    }

    /// Points to scroll per tick with the pointer `at` along a view of this length.
    nonisolated static func step(_ at: CGFloat, length: CGFloat) -> CGFloat {
        let edge = min(36, length / 4)
        if at < edge { return -10 * min(1, (edge - at) / edge) }
        if at > length - edge { return 10 * min(1, (at - (length - edge)) / edge) }
        return 0
    }
}

/// Goes behind a scroll view's content, so a drag near the edge scrolls it.
struct SlideDragScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        EditorSlideDrag.shared.scrollers.add(v)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// A slide in the editor's list or strip: pick it up, or drop another before or after it.
struct EditorSlideRow: ViewModifier {
    var slide: UUID
    var group: SlideGroup
    /// Slides run left to right (the strip) rather than down.
    var horizontal = false
    /// Half the space between slides, so the line sits in the middle.
    var gap: CGFloat = 3
    /// Takes commands and files too (the big editor's column).
    var onCommands: (([SlideCommand]) -> Void)? = nil
    var move: (UUID, EditorSlideDrag.Place) -> Void
    @State private var size = CGSize.zero
    private var drag: EditorSlideDrag { .shared }

    private var here: EditorSlideDrag.Place { .init(group: group.id, before: slide) }
    private var after: EditorSlideDrag.Place {
        let i = group.slides.firstIndex { $0.id == slide } ?? 0
        return .init(group: group.id, before: group.slides[safe: i + 1]?.id)
    }
    private var isLast: Bool { group.slides.last?.id == slide }

    func body(content: Content) -> some View {
        content
            .opacity(drag.source == slide && drag.target != nil ? 0.35 : 1)
            .background {
                GeometryReader { g in
                    Color.clear.onAppear { size = g.size }.onChange(of: g.size) { _, s in size = s }
                }
            }
            .overlay(alignment: horizontal ? .leading : .top) {
                if drag.target == here { EditorInsertLine(horizontal: horizontal).offset(x: horizontal ? -gap : 0, y: horizontal ? 0 : -gap) }
            }
            .overlay(alignment: horizontal ? .trailing : .bottom) {
                if isLast, drag.target == .init(group: group.id, before: nil) {
                    EditorInsertLine(horizontal: horizontal).offset(x: horizontal ? gap : 0, y: horizontal ? 0 : gap)
                }
            }
            .onDrag {
                drag.begin(slide)
                let provider = NSItemProvider(), text = slide.uuidString
                provider.registerDataRepresentation(forTypeIdentifier: UTType.cueScreensSlide.identifier, visibility: .ownProcess) { done in
                    done(Data(text.utf8), nil)
                    return nil
                }
                return provider
            }
            .onDrop(of: onCommands == nil ? [.cueScreensSlide] : [.cueScreensSlide, .cueScreensCommand, .fileURL],
                    delegate: EditorSlideDrop(place: { at in
                        (horizontal ? at.x < size.width / 2 : at.y < size.height / 2) ? here : after
                    }, onCommands: onCommands, move: move))
    }
}

/// A section's name (drops at its top) or its add button (drops at its end, the only place in an empty section).
struct EditorSectionDrop: ViewModifier {
    var group: SlideGroup
    var top: Bool
    var horizontal = false
    var move: (UUID, EditorSlideDrag.Place) -> Void

    func body(content: Content) -> some View {
        let place = EditorSlideDrag.Place(group: group.id, before: top ? group.slides.first?.id : nil)
        content
            .overlay(alignment: .bottom) {
                // With no slide to draw the line on, it goes here.
                if group.slides.isEmpty, EditorSlideDrag.shared.target == place { EditorInsertLine(horizontal: false) }
            }
            .onDrop(of: [.cueScreensSlide], delegate: EditorSlideDrop(place: { _ in place }, onCommands: nil, move: move))
    }
}

/// The line where the slide would land.
private struct EditorInsertLine: View {
    var horizontal: Bool
    var body: some View {
        Capsule().fill(Signal.accent)
            .frame(width: horizontal ? 3 : nil, height: horizontal ? nil : 3)
            .shadow(color: Signal.accent.opacity(0.7), radius: 3)
            .frame(width: horizontal ? 0 : nil, height: horizontal ? nil : 0)
            .allowsHitTesting(false)
    }
}

@MainActor
private struct EditorSlideDrop: DropDelegate {
    var place: (CGPoint) -> EditorSlideDrag.Place
    var onCommands: (([SlideCommand]) -> Void)?
    var move: (UUID, EditorSlideDrag.Place) -> Void
    private var drag: EditorSlideDrag { .shared }

    private func isSlide(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [.cueScreensSlide]) }

    func validateDrop(info: DropInfo) -> Bool {
        isSlide(info) ? drag.source != nil : onCommands != nil && info.hasItemsConforming(to: [.cueScreensCommand, .fileURL])
    }

    func dropEntered(info: DropInfo) { if isSlide(info) { aim(info) } }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isSlide(info) else { return DropProposal(operation: .copy) }
        aim(info)
        return DropProposal(operation: .move)
    }

    private func aim(_ info: DropInfo) {
        let p = place(info.location)
        if drag.target != p { drag.target = p }
    }

    func dropExited(info: DropInfo) { if isSlide(info) { drag.target = nil } }

    func performDrop(info: DropInfo) -> Bool {
        if isSlide(info) {
            defer { drag.end() }
            guard let s = drag.source else { return false }
            move(s, place(info.location))
            return true
        }
        guard let onCommands else { return false }
        let providers = info.itemProviders(for: [.cueScreensCommand, .fileURL])
        for provider in providers {
            _ = provider.loadTransferable(type: SlideCommand.self) { result in
                guard case .success(let c) = result else { return }
                Task { @MainActor in onCommands([c]) }
            }
        }
        return !providers.isEmpty
    }
}

/// "Move to" in a slide's menu: the end of any section, without dragging.
struct MoveSlideMenu: View {
    var slide: UUID
    var groups: [SlideGroup]
    var move: (UUID, EditorSlideDrag.Place) -> Void

    var body: some View {
        Menu("Move to") {
            ForEach(groups) { g in Button(g.name) { move(slide, .init(group: g.id, before: nil)) } }
        }
    }
}
