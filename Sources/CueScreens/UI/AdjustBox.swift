import AppKit
import SwiftUI

// The adjustment box every editor shares: an outline with eight handles. Whatever is sized by hand (a theme's
// text box, an object on a slide, a picture in Edit media, a stage item, a screen on a canvas) uses it, and new
// editors should too, so they all size the same way: the sides being pulled follow the pointer and the opposite
// ones stay exactly where they are.

/// The eight sizing handles, and what a box becomes when one is dragged.
enum BoxHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    var movesLeft: Bool { [.topLeft, .left, .bottomLeft].contains(self) }
    var movesRight: Bool { [.topRight, .right, .bottomRight].contains(self) }
    var movesTop: Bool { [.topLeft, .top, .topRight].contains(self) }
    var movesBottom: Bool { [.bottomLeft, .bottom, .bottomRight].contains(self) }
    var isCorner: Bool { (movesLeft || movesRight) && (movesTop || movesBottom) }

    func point(in b: Box) -> CGPoint {
        let x = movesLeft ? b.x : movesRight ? b.x + b.w : b.x + b.w / 2
        let y = movesTop ? b.y : movesBottom ? b.y + b.h : b.y + b.h / 2
        return CGPoint(x: x, y: y)
    }

    var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            let at: NSCursor.FrameResizePosition = switch self {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return NSCursor.frameResize(position: at, directions: .all)
        }
        switch self {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: return .crosshair
        }
    }

    /// The limits a drag works within.
    struct Rules {
        var keepShape = false
        var minSize = CGSize(width: 20, height: 20)
        /// A side that starts inside this can't be pulled past it. nil lets the box go anywhere.
        var limit: CGRect? = nil
        /// Lines a dragged side lands on when it comes within `within`.
        var snapper: Snapper? = nil
        var within = 0.0
        /// The box's turn in degrees, about its own middle.
        var rotation = 0.0
    }

    struct Result: Equatable {
        var box: Box
        var guidesX: [Double] = []
        var guidesY: [Double] = []
    }

    /// The box after dragging this handle by (dx, dy) from `o`. The sides the handle doesn't move keep their exact
    /// place, also when the size stops at the smallest allowed, at a limit or on a guide. `keepShape` is for
    /// corners: the box grows along its diagonal from the opposite corner.
    func resize(_ o: Box, dx: Double, dy: Double, rules r: Rules) -> Result {
        if r.rotation != 0 { return Result(box: resizeTurned(o, dx: dx, dy: dy, rules: r)) }
        let right = o.x + o.w, bottom = o.y + o.h
        // How far each moving side may go: the limit counts only for a side that starts inside it.
        var maxW = Double.infinity, maxH = Double.infinity
        if let l = r.limit {
            if movesLeft, o.x >= l.minX - 0.5 { maxW = right - l.minX }
            if movesRight, right <= l.maxX + 0.5 { maxW = l.maxX - o.x }
            if movesTop, o.y >= l.minY - 0.5 { maxH = bottom - l.minY }
            if movesBottom, bottom <= l.maxY + 0.5 { maxH = l.maxY - o.y }
        }
        // A box that is already smaller than the smallest allowed doesn't jump when it is picked up.
        let minW = min(r.minSize.width, o.w), minH = min(r.minSize.height, o.h)
        let sideX = movesLeft ? -1.0 : movesRight ? 1.0 : 0.0
        let sideY = movesTop ? -1.0 : movesBottom ? 1.0 : 0.0
        var w = o.w + sideX * dx, h = o.h + sideY * dy
        var out = Result(box: o)

        func snapX(_ w: Double) -> (delta: Double, guide: Double)? {
            guard let s = r.snapper, sideX != 0 else { return nil }
            return Snapper.nearest([movesLeft ? right - w : o.x + w], s.xs, within: r.within)
        }
        func snapY(_ h: Double) -> (delta: Double, guide: Double)? {
            guard let s = r.snapper, sideY != 0 else { return nil }
            return Snapper.nearest([movesTop ? bottom - h : o.y + h], s.ys, within: r.within)
        }

        if r.keepShape, isCorner, o.w > 0, o.h > 0 {
            // Along the diagonal, so the size follows the pointer without jumping between width and height.
            var k = 1 + (sideX * dx * o.w + sideY * dy * o.h) / (o.w * o.w + o.h * o.h)
            let low = max(minW / o.w, minH / o.h), high = min(maxW / o.w, maxH / o.h)
            k = min(max(k, low), max(low, high))
            let sx = snapX(o.w * k), sy = snapY(o.h * k)
            // One guide at a time, the nearer one: landing on both would change the shape.
            if let sx, abs(sx.delta) <= abs(sy?.delta ?? .infinity) {
                let to = (o.w * k + sideX * sx.delta) / o.w
                if to >= low, to <= high { k = to; out.guidesX = [sx.guide] }
            } else if let sy {
                let to = (o.h * k + sideY * sy.delta) / o.h
                if to >= low, to <= high { k = to; out.guidesY = [sy.guide] }
            }
            w = o.w * k; h = o.h * k
        } else {
            if let s = snapX(w) {
                let to = w + sideX * s.delta
                if to >= minW, to <= maxW { w = to; out.guidesX = [s.guide] }
            }
            if let s = snapY(h) {
                let to = h + sideY * s.delta
                if to >= minH, to <= maxH { h = to; out.guidesY = [s.guide] }
            }
            w = min(max(w, minW), max(minW, maxW))
            h = min(max(h, minH), max(minH, maxH))
        }
        // Only the moving sides are rounded to whole points. Rounding x and the width apart makes the still side twitch.
        if movesLeft { let x = (right - w).rounded(); out.box.x = x; out.box.w = right - x }
        if movesRight { out.box.w = (o.x + w).rounded() - o.x }
        if movesTop { let y = (bottom - h).rounded(); out.box.y = y; out.box.h = bottom - y }
        if movesBottom { out.box.h = (o.y + h).rounded() - o.y }
        return out
    }

    /// A turned box: the drag is measured along the box's own sides, and the box is then moved so the side
    /// opposite stays put on the slide (a box turns about its middle, which moves as it grows).
    private func resizeTurned(_ o: Box, dx: Double, dy: Double, rules r: Rules) -> Box {
        let a = r.rotation * .pi / 180
        let own = Rules(keepShape: r.keepShape, minSize: r.minSize)
        var b = resize(o, dx: dx * cos(a) + dy * sin(a), dy: dy * cos(a) - dx * sin(a), rules: own).box
        let oldX = o.x + o.w / 2, oldY = o.y + o.h / 2
        let mx = b.x + b.w / 2 - oldX, my = b.y + b.h / 2 - oldY
        b.x = oldX + mx * cos(a) - my * sin(a) - b.w / 2
        b.y = oldY + mx * sin(a) + my * cos(a) - b.h / 2
        return b
    }
}

/// The outline and its handles, laid over a canvas. It fills the canvas it is put on and lets clicks through
/// everywhere but the handles. Moving the box by its middle is the editor's own.
///
/// Show the new box from a draft while the drag goes on and save it in `onEnd`: saving the library for every
/// step of a drag redraws the whole app, which makes the box lag behind the pointer.
struct AdjustBox: View {
    var box: Box
    /// Points on screen for each point of the canvas.
    var scale: CGSize
    /// The canvas's size on screen. Handles stay fully inside it, so a box as big as the canvas can still be pulled.
    var area: CGSize
    var rotation = 0.0
    var tint: Color = Signal.accent
    /// Read at every step, so Shift and Command count while dragging.
    var rules: (BoxHandle) -> BoxHandle.Rules
    var onResize: (BoxHandle.Result) -> Void
    var onEnd: () -> Void

    @State private var start: Box?

    static let dot: CGFloat = 11
    /// How near a guide pulls, in points on screen.
    static let snapDistance = 6.0

    var body: some View {
        let w = box.w * scale.width, h = box.h * scale.height
        ZStack(alignment: .topLeading) {
            Rectangle().stroke(tint, lineWidth: 1.5)
                .frame(width: max(1, w), height: max(1, h))
                .rotationEffect(.degrees(rotation))
                .position(x: (box.x + box.w / 2) * scale.width, y: (box.y + box.h / 2) * scale.height)
                .allowsHitTesting(false)
            ForEach(BoxHandle.allCases, id: \.self) { hd in
                // On a small box the middle handles would cover the corners.
                if hd.isCorner || (hd.movesLeft || hd.movesRight ? h : w) >= Self.dot * 3 {
                    RoundedRectangle(cornerRadius: 2).fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(tint, lineWidth: 1.5))
                        .frame(width: Self.dot, height: Self.dot)
                        .contentShape(Rectangle().inset(by: -4))
                        .onHover { inside in if start == nil { (inside ? hd.cursor : NSCursor.arrow).set() } }
                        // Before .position, or each handle covers the whole canvas.
                        .highPriorityGesture(drag(hd))
                        .position(Self.place(hd, in: box, scale: scale, area: area, rotation: rotation))
                }
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    /// Where a handle is drawn, on screen.
    static func place(_ hd: BoxHandle, in b: Box, scale: CGSize, area: CGSize, rotation: Double) -> CGPoint {
        let p = hd.point(in: b), a = rotation * .pi / 180
        let midX = (b.x + b.w / 2) * scale.width, midY = (b.y + b.h / 2) * scale.height
        let ox = p.x * scale.width - midX, oy = p.y * scale.height - midY
        let x = midX + ox * cos(a) - oy * sin(a), y = midY + ox * sin(a) + oy * cos(a)
        let half = dot / 2 + 1
        return CGPoint(x: min(max(x, half), max(half, area.width - half)), y: min(max(y, half), max(half, area.height - half)))
    }

    /// Measured in the window: measured on the handle, which moves with the drag, the distance would feed back on
    /// itself and the box would shake.
    private func drag(_ hd: BoxHandle) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                // A press alone changes nothing.
                if start == nil, v.translation == .zero { return }
                let o = start ?? box
                if start == nil { start = o }
                onResize(hd.resize(o, dx: v.translation.width / scale.width, dy: v.translation.height / scale.height, rules: rules(hd)))
            }
            .onEnded { _ in
                guard start != nil else { return }
                start = nil
                NSCursor.arrow.set()
                onEnd()
            }
    }
}

/// The lines a box has landed on, drawn while it is dragged.
struct SnapGuides: View {
    var xs: [Double]
    var ys: [Double]
    var scale: CGSize
    var area: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(xs, id: \.self) { x in
                Rectangle().fill(Color.pink).frame(width: 1, height: area.height).position(x: x * scale.width, y: area.height / 2)
            }
            ForEach(ys, id: \.self) { y in
                Rectangle().fill(Color.pink).frame(width: area.width, height: 1).position(x: area.width / 2, y: y * scale.height)
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

extension Snapper {
    /// Command or Option held means place it freely.
    @MainActor static var off: Bool { !NSEvent.modifierFlags.isDisjoint(with: [.command, .option]) }

    /// A box being moved, nudged so its sides or middle land on a guide.
    func move(_ b: Box, within: Double) -> BoxHandle.Result {
        var r = BoxHandle.Result(box: b)
        if let m = Self.nearest([b.x, b.x + b.w / 2, b.x + b.w], xs, within: within) { r.box.x += m.delta; r.guidesX = [m.guide] }
        if let m = Self.nearest([b.y, b.y + b.h / 2, b.y + b.h], ys, within: within) { r.box.y += m.delta; r.guidesY = [m.guide] }
        return r
    }
}
