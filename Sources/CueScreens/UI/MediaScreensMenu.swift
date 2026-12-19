import SwiftUI

/// "Show on" in a video's or picture's right-click menu: as the look decides, all screens, or a pick of screens
/// (stage screens too). The sound plays wherever the picture shows, or doesn't.
struct MediaScreensMenu: View {
    var media: MediaRef
    var set: (MediaScreens?) -> Void
    var store = Store.shared

    var body: some View {
        let screens = store.show.screens.filter(\.enabled)
        Menu("Show on: \(MediaRouting.summary(media, screens: screens))") {
            check("As the look decides", media.screens == nil) { apply(nil) }
            check("All screens", media.screens == .all) { apply(.all) }
            Divider()
            ForEach(screens) { sc in
                let on = media.picked(for: sc.id) ?? (sc.role == .audience)
                check(sc.role == .stage ? "\(sc.name) (stage)" : sc.name, media.screens != nil && on) {
                    apply(MediaRouting.toggle(media, screen: sc.id, all: screens))
                }
            }
        }
        .help("Which screens show this. Pick only the stage screen to play a video for the people on stage while the room keeps the words. The sound still plays.")
    }

    private func check(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if on { Label(title, systemImage: "checkmark") } else { Text(title) } }
    }

    /// Saves the pick, and changes what is playing now when it is this media.
    private func apply(_ s: MediaScreens?) {
        set(s)
        let live = Live.shared
        if var m = live.media, m.id == media.id || (m.path == media.path && m.kind == media.kind) {
            m.screens = s
            live.media = m
        }
    }
}
