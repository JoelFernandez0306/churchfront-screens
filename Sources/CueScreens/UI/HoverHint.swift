import SwiftUI

/// A label that appears under a control after the pointer rests on it, for the top bar's icon buttons.
/// It shows sooner than the Mac's own tooltip, which waits; the two together put two labels on screen, so this
/// takes the place of `.help` and gives VoiceOver the same words.
struct HoverHint: ViewModifier {
    var text: String
    /// Which side the label lines up with: centered, or kept inside the window for a control at its edge.
    var edge: HorizontalAlignment = .center
    @State private var shown = false
    @State private var pending: DispatchWorkItem?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                pending?.cancel()
                if inside {
                    let work = DispatchWorkItem { shown = true }
                    pending = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
                } else {
                    shown = false
                }
            }
            .overlay(alignment: Alignment(horizontal: edge, vertical: .top)) {
                if shown {
                    label
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Signal.surfaceRaised))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Signal.lineStrong))
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .offset(y: 34)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .zIndex(shown ? 10 : 0)
    }

    /// One line for a short hint; a long one wraps at a readable width.
    @ViewBuilder private var label: some View {
        let t = Text(text).font(Signal.sans(11, .medium)).foregroundStyle(Signal.ink)
        if text.count > HoverHint.oneLine {
            t.frame(width: 260, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        } else {
            t.fixedSize()
        }
    }

    /// Characters that still fit on one line of the label.
    static let oneLine = 44
}

extension View {
    /// Says what a control does when the pointer rests on it, also where the Mac's tooltips don't appear.
    func hoverHint(_ text: String, edge: HorizontalAlignment = .center) -> some View {
        modifier(HoverHint(text: text, edge: edge)).accessibilityHint(text)
    }
}
