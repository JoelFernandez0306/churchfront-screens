import SwiftUI

/// Helpers for the Overlays panel, where a church runs what its middle screen shows: a picture or video dropped
/// on the panel becomes an overlay, any overlay opens for editing from its right-click menu, and the panel says
/// which screens the current look shows overlays on.
enum OverlayTools {
    /// A new overlay that fills the canvas with a dropped picture or video (videos loop, without sound).
    static func overlay(for m: MediaRef) -> Prop? {
        guard m.kind == .image || m.kind == .video else { return nil }
        var media = m
        media.id = UUID()
        if media.kind == .video { media.loop = true; media.muted = true }
        let name = (m.name as NSString).deletingPathExtension
        return Prop(name: name.isEmpty ? "Overlay" : name, elements: [SlideElement(kind: .media, box: .full, media: media)])
    }

    /// The screens the look shows overlays on, by name.
    static func screens(showingOverlaysIn look: Look, screens: [ScreenConfig]) -> [String] {
        screens.filter { $0.enabled && $0.role == .audience && look.look(for: $0.id).layers.contains(.props) }.map(\.name)
    }
}

/// An overlay's name and canvas, opened from its tile.
struct OverlayEditSheet: View {
    var propID: UUID
    var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let i = store.show.props.firstIndex(where: { $0.id == propID }) {
                let p = store.showBinding.props[i]
                HStack {
                    TextField("Name", text: p.name).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
                PropCanvasEditor(prop: p)
            } else {
                Text("This overlay is gone.")
                Button("Close") { dismiss() }
            }
        }
        .padding(20)
        .frame(minWidth: 820, minHeight: 620)
    }
}
