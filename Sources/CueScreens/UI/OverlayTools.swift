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

    /// Turns pictures and videos into overlays, one each, and keeps the files in the media bin. The new overlays' ids.
    @MainActor static func add(media: [MediaRef], collection: UUID?) -> [UUID] {
        let made = media.compactMap(overlay(for:))
        guard !made.isEmpty else { return [] }
        Store.shared.editShow { add(made, collection: collection, to: &$0) }
        Store.shared.addToMediaBin(media)
        return made.map(\.id)
    }

    /// An empty overlay to design. Its id.
    @MainActor static func addBlank(collection: UUID?) -> UUID {
        let taken = Set(Store.shared.show.props.map { $0.name.lowercased() })
        let p = Prop(name: LibraryBundle.unique("Overlay", taken: taken))
        Store.shared.editShow { add([p], collection: collection, to: &$0) }
        return p.id
    }

    /// A copy right after the original, in the collection being looked at too. Its id.
    static func duplicate(_ id: UUID, collection: UUID?, in s: inout ShowConfig) -> UUID? {
        guard let i = s.props.firstIndex(where: { $0.id == id }) else { return nil }
        var c = s.props[i]
        c.id = UUID(); c.name += " copy"
        s.props.insert(c, at: i + 1)
        if let j = s.propCollections.firstIndex(where: { $0.id == collection }) {
            let at = s.propCollections[j].items.firstIndex(of: id).map { $0 + 1 } ?? s.propCollections[j].items.count
            s.propCollections[j].items.insert(c.id, at: at)
        }
        return c.id
    }

    /// Deletes an overlay, taking it off the screens first.
    @MainActor static func delete(_ id: UUID) {
        if Live.shared.props.contains(id) { Live.shared.perform(.toggleProp(id)) }
        Store.shared.editShow { $0.props.removeAll { $0.id == id } }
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

/// The right-click menu of an overlay, in the panel and in the big editor's list.
struct OverlayMenu: View {
    var overlay: Prop
    /// The collection being looked at, which a copy joins.
    var collection: UUID?
    var edit: (UUID) -> Void
    var store = Store.shared

    var body: some View {
        Button("Edit overlay") { edit(overlay.id) }
        Button("Duplicate") { store.editShow { _ = OverlayTools.duplicate(overlay.id, collection: collection, in: &$0) } }
        Divider()
        CollectionMembership(path: \.propCollections, itemID: overlay.id)
        Divider()
        Button("Delete overlay", role: .destructive) { OverlayTools.delete(overlay.id) }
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
