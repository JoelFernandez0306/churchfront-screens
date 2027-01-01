import SwiftUI

/// The switches of the left column: Custom Tools Cues, with the camera cues right under it. The same with the
/// Custom Tools Cues panel open or closed, so the Baptism Cue never ends up below an open panel.
struct CueSwitches: View {
    var body: some View {
        VStack(spacing: 0) {
            CueStackBar()
            CameraCueBar()
        }
    }
}

/// The camera cues, one row each, made like the Custom Tools Cues row: press for the camera on the screens, press
/// again for back to normal. In Show and Edit mode alike. Right-click to set it up.
struct CameraCueBar: View {
    var store = Store.shared

    var body: some View {
        VStack(spacing: 0) {
            ForEach(store.show.cameraCues) { CameraCueRow(cue: $0) }
        }
    }
}

struct CameraCueRow: View {
    var cue: CameraCue
    var cues = CameraCues.shared
    var store = Store.shared
    var live = Live.shared
    @State private var hovering = false
    @State private var confirmDelete = false

    private enum Status { case off, waiting, on }
    private var status: Status {
        guard cues.activeID == cue.id else { return .off }
        return cues.isOn ? .on : .waiting
    }
    private var screenNames: [String] {
        let ids = cue.screenIDs(in: store.show.screens)
        return store.show.screens.filter { ids.contains($0.id) }.map(\.name)
    }
    private var needsSetup: Bool { cue.source == nil || screenNames.isEmpty }

    var body: some View {
        Button(action: press) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(dot).frame(width: 6, height: 6)
                    Caps(cue.name, color: status == .on ? Signal.ink : Signal.inkMuted).lineLimit(1)
                    Spacer(minLength: 4)
                    if status == .waiting { ProgressView().controlSize(.small) }
                    SwitchFace(isOn: status != .off).padding(.trailing, 8)   // in line with the switch above
                }
                .frame(height: 36)
                if let detail {
                    Text(detail).font(Signal.sans(11)).foregroundStyle(status == .off ? Signal.inkSubtle : Signal.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 14).padding(.bottom, 8)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint)
            .background(Signal.surfaceHeader)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(status == .off ? "Shows this camera on the screens. Press again to go back to normal. Right-click to change how it looks."
                             : "Puts the screens back to normal")
        .contextMenu { menu }
        .confirmationDialog("Delete \(cue.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { store.editShow { $0.cameraCues.removeAll { $0.id == cue.id } } }
        }
    }

    private func press() {
        if status == .off, needsSetup { CameraCueWindow.open(cue.id) } else { cues.press(cue.id) }
    }

    /// The line under the name: what is missing, or what is happening. Nothing when it is off and ready.
    private var detail: String? {
        switch status {
        case .off:
            if cue.source == nil { return "Press to choose the camera" }
            if screenNames.isEmpty { return "Press to choose the screens" }
            return nil
        case .waiting:
            guard case .waiting(_, since: let since) = cues.phase, live.now.timeIntervalSince(since) > 4 else { return "Connecting to the camera…" }
            if cue.source?.kind == .ndi, NDIFeed.runtime == nil { return "This Mac needs the free NDI runtime. Right-click, Edit the look… to get it." }
            return "No picture yet. Open the camera app on the phone. Press to cancel."
        case .on:
            return cues.stalled ? "The picture stopped. Check the phone, or press for normal."
                                : "On \(screenNames.joined(separator: ", ")). Press for back to normal."
        }
    }

    private var dot: Color {
        switch status {
        case .on: cues.stalled ? Signal.warning : Signal.program
        case .waiting: Signal.warning
        case .off: Signal.inkSubtle
        }
    }
    /// Colored only while the camera is on or connecting, so nobody forgets it is up.
    private var tint: Color {
        switch status {
        case .on: cues.stalled ? Signal.warningSoft : Signal.program.opacity(0.22)
        case .waiting: Signal.warningSoft
        case .off: hovering ? Signal.surfaceRaised : .clear
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Edit the look…") { CameraCueWindow.open(cue.id) }
        Toggle("Show the words over the picture", isOn: Binding(get: { cue.showWords }, set: { on in edit { $0.showWords = on } }))
        Divider()
        Button("Add another camera cue") {
            let new = CameraCue(name: "Camera Cue \(store.show.cameraCues.count + 1)")
            store.editShow { $0.cameraCues.append(new) }
            CameraCueWindow.open(new.id)
        }
        if store.show.cameraCues.count > 1 { Button("Delete…", role: .destructive) { confirmDelete = true } }
    }

    private func edit(_ body: (inout CameraCue) -> Void) {
        store.editShow { s in if let i = s.cameraCues.firstIndex(where: { $0.id == cue.id }) { body(&s.cameraCues[i]) } }
    }
}
