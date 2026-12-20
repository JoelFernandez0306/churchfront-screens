import Foundation

/// Which song the automatic slide changes act on, kept apart from what the operator has open.
///
/// A track app leads the lyrics while someone edits announcements, adds the sermon or fixes another song. The
/// song being followed must stay the one the music is playing, never whatever was clicked last, so the room
/// always gets the right words. These are pure rules so the self-tests can pin them.
enum FollowTarget {
    /// The song a section call (guide track, MIDI section marker) is for.
    /// - cued: the song a connected playback app named, when one is connected.
    /// - open: the song open for the operator (nil when what is open is not a song).
    /// - editing: the operator is in Edit mode, so what is open is being worked on, not cued.
    /// - live: the song whose slide is on the screens.
    /// - selected: the song of the service item picked in the playlist.
    static func song(cued: UUID?, open: UUID?, editing: Bool, live: UUID?, selected: UUID?) -> UUID? {
        if let cued { return cued }
        // In Show mode, opening the next song is how the operator cues it for a MIDI or guide-only set.
        if !editing, let open { return open }
        return live ?? (editing ? nil : selected)
    }

    /// Whether a song a playback app just cued may be opened in the operator's slide grid.
    /// Only when that takes nothing from them: they are not editing, and what they have open is nothing, the song
    /// on the screens, or the song that was followed before.
    static func mayOpenForOperator(open: UUID?, editing: Bool, live: UUID?, previous: UUID?) -> Bool {
        if editing { return false }
        guard let open else { return true }
        return open == live || open == previous
    }
}
