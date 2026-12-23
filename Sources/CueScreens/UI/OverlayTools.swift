import SwiftUI
import UniformTypeIdentifiers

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

    /// The pictures and videos chosen in an open panel, or none.
    @MainActor static func pickFiles() -> [MediaRef] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .movie]
        panel.message = "Choose pictures or videos. Each becomes an overlay."
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap(MediaRef.from(url:))
    }

    /// Adds overlays to the show, and to the collection being looked at, so a new one is never out of sight.
    static func add(_ made: [Prop], collection: UUID?, to s: inout ShowConfig) {
        s.props.append(contentsOf: made)
        if let i = s.propCollections.firstIndex(where: { $0.id == collection }) { s.propCollections[i].items += made.map(\.id) }
    }

    /// Whether a screen shows overlays in a look.
    static func setShows(_ on: Bool, screen: UUID, look: UUID, in s: inout ShowConfig) {
        guard let i = s.looks.firstIndex(where: { $0.id == look }) else { return }
        var l = s.looks[i].look(for: screen)
        if on { l.layers.insert(.props) } else { l.layers.remove(.props) }
        s.looks[i].screens[screen] = l
    }

    /// Gives every look the overlay screens of one look, so overlays stay on the same screens when the look changes.
    static func copyScreens(from look: UUID, in s: inout ShowConfig) {
        guard let from = s.looks.first(where: { $0.id == look }) else { return }
        for screen in s.screens where screen.role == .audience {
            let on = from.look(for: screen.id).layers.contains(.props)
            for other in s.looks where other.id != look { setShows(on, screen: screen.id, look: other.id, in: &s) }
        }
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

/// Which screens show overlays in the look being used, and the menu that changes them: a church that runs its
/// middle screen with overlays turns the side screens off here.
struct OverlayScreensMenu: View {
    var store = Store.shared

    var body: some View {
        let look = store.currentLook
        let shownOn = OverlayTools.screens(showingOverlaysIn: look, screens: store.show.screens)
        Menu {
            Section("Show overlays on (\(look.name) look)") {
                ForEach(store.show.screens.filter { $0.enabled && $0.role == .audience }) { s in
                    Toggle(s.name, isOn: Binding(
                        get: { store.currentLook.look(for: s.id).layers.contains(.props) },
                        set: { on in store.editShow { OverlayTools.setShows(on, screen: s.id, look: look.id, in: &$0) } }))
                }
            }
            if store.show.looks.count > 1 {
                Divider()
                Button("Use these screens in every look") { store.editShow { OverlayTools.copyScreens(from: look.id, in: &$0) } }
            }
        } label: {
            HStack(spacing: 5) {
                Text(shownOn.isEmpty ? "The \(look.name) look shows overlays on no screen." : "Shows on \(ListFormatter.localizedString(byJoining: shownOn)) in the \(look.name) look.")
                    .font(Signal.sans(11)).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Signal.inkMuted).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain)
        .help("Choose which screens show overlays, such as only the middle one")
    }
}
