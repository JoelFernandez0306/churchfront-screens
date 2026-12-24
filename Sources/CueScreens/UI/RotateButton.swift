import SwiftUI

/// The seconds in a presentation's header, left of its settings button: every slide in it stays up
/// that long, then the next, around and around. 0 waits for the operator.
struct RotateButton: View {
    var presentation: Presentation
    @State private var open = false
    @State private var typed = ""
    @FocusState private var typing: Bool
    var ui = UIState.shared
    var store = Store.shared

    static let presets: [Double] = [5, 8, 10, 15, 20, 30]

    private var on: Bool { presentation.advanceMixed || presentation.advanceShared != nil }
    private var label: String {
        presentation.advanceMixed ? "Mixed" : Presentation.secondsText(presentation.advanceShared ?? 0)
    }

    /// The seconds in what was typed ("10", "7.5", "7,5", "10 s"); nil when it isn't a time.
    static func seconds(from text: String) -> Double? {
        let t = text.lowercased().replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: CharacterSet(charactersIn: "s").union(.whitespaces))
        guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
        return v
    }

    var body: some View {
        Button {
            typed = presentation.advanceShared.map { Presentation.secondsText($0).replacingOccurrences(of: " s", with: "") } ?? "0"
            open.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer").font(.system(size: 10))
                Text(label).font(Signal.mono(11)).lineLimit(1)
            }
            .foregroundStyle(on ? Signal.accent : Signal.inkMuted)
            .padding(.horizontal, 8).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(on ? Signal.accent.opacity(0.12) : Signal.surfaceRaised.opacity(0.6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .disabled(ui.gate(.editSlides) != .open)
        .help(on ? "These slides change by themselves. Click to change the seconds; 0 turns it off."
                 : "Slide show: set the seconds each slide stays up. 0 is off.")
        .popover(isPresented: $open, arrowEdge: .bottom) { panel }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caps("Slide show")
            HStack(spacing: 8) {
                Text("Change slides every").font(Signal.bodySm)
                TextField("0", text: $typed).textFieldStyle(.roundedBorder).frame(width: 56).font(Signal.mono(12))
                    .focused($typing).onSubmit(setTyped)
                Text("seconds").font(Signal.bodySm)
                Button("Set", action: setTyped).disabled(Self.seconds(from: typed) == nil)
            }
            HStack(spacing: 6) {
                Button("Off") { set(0) }
                ForEach(Self.presets, id: \.self) { s in Button("\(Int(s))") { set(s) } }
            }
            .controlSize(.small)
            Text("Click a slide to start. The slides go around until you click something else.")
                .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            let own = presentation.advanceOwnCount
            if own > 0 || presentation.advanceMixed {
                Text(presentation.advanceMixed ? "Some slides have their own time. Setting one here replaces them."
                     : "\(own) slide\(own == 1 ? " has its" : "s have their") own time. Setting one here replaces \(own == 1 ? "it" : "them").")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
        }
        .padding(14)
        .onAppear { typing = true }
    }

    private func setTyped() {
        guard let s = Self.seconds(from: typed) else { NSSound.beep(); return }
        set(s)
    }

    private func set(_ s: Double) {
        open = false
        guard ui.allows(.editSlides), var p = store.presentation(presentation.id) else { return }
        p.rotate(every: s)
        store.update(p)
    }
}
