import SwiftUI

/// The camera cues, one big button each, along the bottom of the left column under Churchfront Cues: press for the
/// camera on the screens, press again for back to normal. In Show and Edit mode alike. Right-click to set it up.
struct CameraCueBar: View {
    var store = Store.shared

    var body: some View {
        VStack(spacing: 6) {
            ForEach(store.show.cameraCues) { CameraCueButton(cue: $0) }
        }
        .padding(store.show.cameraCues.isEmpty ? 0 : 8)
        .background(Signal.surfaceHeader)
        .overlay(alignment: .top) { Hairline() }
    }
}

struct CameraCueButton: View {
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
            HStack(spacing: 10) {
                Image(systemName: status == .on ? "video.fill" : "video").font(.system(size: 14, weight: .semibold)).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(cue.name).font(Signal.sans(13, .bold)).lineLimit(1)
                    Text(detail).font(Signal.sans(11)).opacity(0.85).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if status == .on { Text("ON").font(Signal.sans(11, .heavy)) }
                if status == .waiting { ProgressView().controlSize(.small) }
            }
            .foregroundStyle(status == .on ? Signal.onDanger : Signal.ink)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(border))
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

    private var detail: String {
        switch status {
        case .off:
            if cue.source == nil { return "Press to choose the camera" }
            if screenNames.isEmpty { return "Press to choose the screens" }
            return "Show on \(screenNames.joined(separator: ", "))"
        case .waiting:
            guard case .waiting(_, since: let since) = cues.phase, live.now.timeIntervalSince(since) > 4 else { return "Connecting to the camera…" }
            if cue.source?.kind == .ndi, NDIFeed.runtime == nil { return "NDI isn't installed on this Mac" }
            return "No picture yet. Open the camera app on the phone. Press to cancel."
        case .on:
            return cues.stalled ? "The picture stopped. Check the phone, or press for normal." : "On the screens. Press for back to normal."
        }
    }

    private var fill: Color {
        switch status {
        case .on: cues.stalled ? Signal.warning : Signal.program
        case .waiting: Signal.warningSoft
        case .off: hovering ? Signal.surfaceRaised : Signal.surface
        }
    }
    private var border: Color {
        switch status { case .on: .clear; case .waiting: Signal.warning; case .off: Signal.lineStrong }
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
