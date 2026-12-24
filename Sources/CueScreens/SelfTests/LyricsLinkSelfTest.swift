// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import Network

/// Innovation Lyrics (the church's backing-track player) driving the slides over Churchfront Sync, end to end: a real
/// TCP connection to the sync port, sending the exact lines Lyrics sends. The same lines are checked against Lyrics'
/// own message code in its tests (church-platform apps/booth-tracks, `ScreensContractTests`), so a change on either side
/// fails one of the two.
@MainActor
enum LyricsLinkSelfTest {
    static let lines = """
    {"app":"Innovation Lyrics","role":"playback","type":"hello","v":1}
    {"length":24,"title":"Lyrics Link Test","type":"song","v":1}
    {"length":24,"sections":[{"end":4,"name":"Intro","start":0},{"end":12,"name":"Verse 1","start":4},{"end":20,"name":"Chorus","start":12},{"end":24,"name":"Outro","start":20}],"title":"Lyrics Link Test","type":"map","v":1}
    {"position":0,"rate":1,"state":"stopped","title":"Lyrics Link Test","type":"transport","v":1}
    {"position":5,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}
    {"end":20,"index":0,"name":"Chorus","position":13,"start":12,"title":"Lyrics Link Test","type":"section","v":1}
    {"position":13,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}
    {"position":9,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}
    {"position":0,"rate":1,"state":"stopped","title":"Lyrics Link Test","type":"transport","v":1}
    """.components(separatedBy: "\n")

    static func run(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, sync = PlaybackSync.shared
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        live.perform(.clearAll, source: "test")
        // Untimed, as a song imported from ProPresenter is: the map from Lyrics gives each slide its time.
        let song = Presentation(name: "Lyrics Link Test", kind: .song, groups: [
            SlideGroup(name: "Verse 1", color: .white, slides: [.text("first verse line"), .text("second verse line")]),
            SlideGroup(name: "Chorus", color: .white, slides: [.text("chorus line")])])
        store.update(song)

        let settings = store.show.control
        check("lyrics.syncOnByDefault", settings.syncEnabled && settings.followPlayback)
        if !sync.status.hasPrefix("Listening") { sync.start(); await wait(1) }
        check("lyrics.listening", sync.status.hasPrefix("Listening"))

        let c = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(settings.syncPort))!, using: .tcp)
        c.start(queue: .main)
        for _ in 0..<30 where c.state != .ready { await wait(0.1) }
        check("lyrics.connects", c.state == .ready)
        func send(_ i: Int) async {
            c.send(content: Data((lines[i] + "\n").utf8), completion: .contentProcessed { _ in })
            await wait(0.6)
        }
        func shown() -> Int? { Live.shared.slide?.presentationID == song.id ? Live.shared.slide?.index : nil }

        await send(0)
        check("lyrics.namedPeer", sync.peers.contains("Innovation Lyrics"))
        await send(1); await send(2)
        check("lyrics.songFound", sync.presentationID == song.id)
        let timed = store.presentation(song.id)
        check("lyrics.mapTimesSlides", timed?.timelineFromMap == true && timed?.timeline.map(\.time) == [4, 8, 12])
        await send(3)
        // Play at 0:05, in the first verse: its first line.
        await send(4)
        check("lyrics.playShowsVerse", shown() == 0)
        // A jump to the chorus (a section key), then back into the verse's second half.
        await send(5); await send(6)
        check("lyrics.jumpShowsChorus", shown() == 2)
        await send(7)
        check("lyrics.backShowsSecondLine", shown() == 1)
        // Stop keeps what is up; the operator decides what comes next.
        await send(8)
        check("lyrics.stopKeepsSlide", shown() == 1 && !sync.playing)
        c.cancel()
        await wait(0.3)
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
    }
}
#endif
