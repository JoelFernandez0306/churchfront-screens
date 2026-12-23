import Foundation

/// Which screens a video or picture shows on, picked from its right-click menu. Left unpicked (nil), media follows
/// each look as before: presentation screens whose look shows the media layer. Picked, it shows only on those
/// screens, stage screens included, whatever the look; the sound plays either way. A kids' song with moves can
/// play on the stage TV for the children while the front screens keep the words.
enum MediaScreens: Codable, Hashable {
    case all                    // every screen, the stage screens too
    case only(Set<UUID>)        // just these screens
}

extension MediaRef {
    /// Nil when this media follows the look; otherwise whether it shows on this screen.
    func picked(for screenID: UUID) -> Bool? {
        switch screens {
        case nil: nil
        case .all: true
        case .only(let ids): ids.contains(screenID)
        }
    }
}

@MainActor
enum MediaRouting {
    /// The main media layer for one screen: picked screens first, then the look (presentation screens only).
    static func main(for screen: ScreenConfig?, look: ScreenLook) -> MediaRef? {
        if let screen, let m = CameraCues.shared.media(on: screen.id) { return m }
        let live = Live.shared
        if let m = live.media, let screen, let shown = m.picked(for: screen.id) { return shown ? m : nil }
        guard screen?.role != .stage, look.layers.contains(.media) else { return nil }
        return live.media ?? (live.logo ? Store.shared.show.logo : nil)
    }

    /// Whether picked media is playing on this stage screen, in place of its stage layout.
    static func onStage(_ screen: ScreenConfig?) -> MediaRef? {
        if let screen, screen.role == .stage, let m = CameraCues.shared.media(on: screen.id) { return m }
        guard let screen, screen.role == .stage, let m = Live.shared.media, m.picked(for: screen.id) == true,
              m.kind != .audio else { return nil }
        return m
    }

    /// The words for the right-click menu: "Look decides", "All screens" or the picked screens' names.
    static func summary(_ m: MediaRef, screens: [ScreenConfig]) -> String {
        switch m.screens {
        case nil: return "As the look decides"
        case .all: return "All screens"
        case .only(let ids):
            let names = screens.filter { ids.contains($0.id) }.map(\.name)
            return names.isEmpty ? "No screen (sound only)" : names.joined(separator: ", ")
        }
    }

    /// Turns one screen on or off in a pick, starting from what shows now.
    static func toggle(_ m: MediaRef, screen: UUID, all: [ScreenConfig]) -> MediaScreens {
        var ids: Set<UUID>
        switch m.screens {
        case .only(let s): ids = s
        case .all: ids = Set(all.map(\.id))
        case nil: ids = Set(all.filter { $0.role == .audience }.map(\.id))
        }
        if ids.contains(screen) { ids.remove(screen) } else { ids.insert(screen) }
        return ids == Set(all.map(\.id)) ? .all : .only(ids)
    }
}
