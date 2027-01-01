// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import Network

/// Innovation Lyrics (the church's backing-track player) driving the slides over Custom Tools Sync, end to end: a real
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
    {"cues":[{"slide":1,"time":2},{"slide":3,"time":6},{"slide":2,"time":10}],"length":24,"sections":[{"end":4,"name":"Intro","start":0},{"end":12,"name":"Verse 1","start":4},{"end":20,"name":"Chorus","start":12},{"end":24,"name":"Outro","start":20}],"title":"Lyrics Link Test","type":"map","v":1}
    {"position":7,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}
    {"title":"Lyrics Link Test","type":"request","v":1,"what":"slides"}
    {"index":0,"name":"Verse 1","title":"Lyrics Link Test","to":4,"type":"next","v":1}
    {"title":"Lyrics Link Test","type":"next","v":1}
    {"at":12,"index":0,"name":"Verse 1","title":"Lyrics Link Test","to":4,"type":"next","v":1}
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
        func raw(_ line: String) async {
            c.send(content: Data((line + "\n").utf8), completion: .contentProcessed { _ in })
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
        // Slide triggers made in Lyrics: slide 1 at 0:02, slide 3 at 0:06, slide 2 at 0:10. They replace the
        // timing from the sections, and at 0:07 the third slide (the chorus) is up.
        await send(9)
        let cued = store.presentation(song.id)?.timedOrder()
        check("lyrics.cuesTimeSlides", cued?.map(\.index) == [0, 2, 1] && cued?.map(\.time) == [2, 6, 10])
        await send(10)
        check("lyrics.cuesFollowPlayhead", shown() == 2)
        // The slide list for Lyrics' trigger screen, numbered as the triggers count them.
        final class Box: @unchecked Sendable { var data = Data() }
        let answer = Box()
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, _, _ in if let d { answer.data.append(d) } }
        await send(11)
        let words = sync.slidesMessage()?["slides"] as? [[String: Any]]
        check("lyrics.slideList", words?.compactMap { $0["slide"] as? Int } == [1, 2, 3] && words?.last?["group"] as? String == "Chorus")
        check("lyrics.slideListSent", String(decoding: answer.data, as: UTF8.self).contains("\"slides\""))
        // Spontaneous mode. The slides are timed 1 at 0:02, 3 at 0:06, 2 at 0:10, and 3 is up at 0:07. Verse 1 (0:04) is
        // counted in: with no words timed at its start, the slide due there (1) goes up at once and stays through the
        // count. Taken back, the slide due now returns.
        await raw(#"{"position":7,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}"#)
        await send(12)
        check("lyrics.nextShowsAtOnce", shown() == 0)
        await raw(#"{"position":7.4,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}"#)
        check("lyrics.nextHoldsThroughCount", shown() == 0)
        await send(13)
        check("lyrics.nextTakenBack", shown() == 2)
        // While holding (paused) the last words stay; the next part's slide goes up at its count and the part starting
        // goes on from there.
        await raw(#"{"position":8.5,"rate":1,"state":"paused","title":"Lyrics Link Test","type":"transport","v":1}"#)
        check("lyrics.holdKeepsWords", shown() == 2)
        await send(12)
        check("lyrics.nextWhileHolding", shown() == 0)
        await send(13)
        check("lyrics.nextTakenBackWhileHolding", shown() == 2)
        await send(12)
        await raw(#"{"end":12,"index":0,"name":"Verse 1","position":4,"start":4,"title":"Lyrics Link Test","type":"section","v":1}"#)
        await raw(#"{"position":4.2,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}"#)
        check("lyrics.partStarts", shown() == 0)
        await wait(1.2)
        check("lyrics.partGoesOn", shown() == 2)
        // A loop of 0:04 to 0:12: just before it goes round, the verse's slide is up already.
        await raw(#"{"position":10.5,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}"#)
        check("lyrics.beforeLoop", shown() == 1)
        await send(14)
        await wait(0.5)
        check("lyrics.loopShowsItsStartEarly", shown() == 0)
        await raw(#"{"position":0,"rate":1,"state":"stopped","title":"Lyrics Link Test","type":"transport","v":1}"#)
        // Each slide has a ref, and a trigger with a ref follows that slide whatever number it now has. A ref to a
        // slide that is gone drops its trigger; one without a ref still goes by number.
        check("lyrics.slideRefs", words?.allSatisfy { ($0["ref"] as? String)?.contains("#") == true } == true)
        if let p = store.presentation(song.id) {
            let refs = PlaybackSync.slideRefs(p)
            sync.applyCues([["slide": 1, "ref": refs[2], "time": 3], ["slide": 3, "ref": "gone#0", "time": 4],
                            ["slide": 2, "time": 5]])
            let byRef = store.presentation(song.id)?.timedOrder()
            check("lyrics.cuesByRef", byRef?.map(\.index) == [2, 1] && byRef?.map(\.time) == [3, 5])
        } else {
            check("lyrics.cuesByRef", false)
        }
        // A two-slide chorus added at the top by mistake and then removed: each trigger, sent back by ref, lands on
        // the same slide, and once they are gone every slide has its number and ref back.
        if var p = store.presentation(song.id) {
            let before = PlaybackSync.slideRefs(p)
            let cues: [[String: Any]] = [["slide": 2, "ref": before[1], "time": 3], ["slide": 3, "ref": before[2], "time": 5]]
            let extra = SlideGroup(name: "Chorus", color: .white, slides: [.text("extra one"), .text("extra two")])
            p.groups.insert(extra, at: 0)
            store.update(p)
            sync.applyCues(cues)
            let crowded = store.presentation(song.id)?.timedOrder().map(\.index)
            p.groups.removeFirst()
            store.update(p)
            sync.applyCues(cues)
            let after = store.presentation(song.id)
            check("lyrics.addRemoveKeepsNumbers", crowded == [3, 4] && after?.timedOrder().map(\.index) == [1, 2]
                  && after.map(PlaybackSync.slideRefs) == before)
        } else {
            check("lyrics.addRemoveKeepsNumbers", false)
        }
        // Play from the top takes the screen at once: a walk-in slide that is up comes down before the first
        // trigger (0:02), not when it fires.
        let walkIn = Presentation(name: "Lyrics Link Walk-in", kind: .other, groups: [
            SlideGroup(name: "Welcome", color: .white, slides: [.text("welcome")])])
        store.update(walkIn)
        await raw(#"{"position":0,"rate":1,"state":"stopped","title":"Lyrics Link Test","type":"transport","v":1}"#)
        live.perform(.triggerSlide(presentation: walkIn.id, index: 0), source: "test")
        await wait(0.3)
        let walkUp = live.slide?.presentationID == walkIn.id
        await raw(#"{"position":0.1,"rate":1,"state":"playing","title":"Lyrics Link Test","type":"transport","v":1}"#)
        check("lyrics.playTakesScreen", walkUp && live.slide?.presentationID != walkIn.id)
        await raw(#"{"position":0.2,"rate":1,"state":"stopped","title":"Lyrics Link Test","type":"transport","v":1}"#)
        store.delete(walkIn.id)
        check("lyrics.noItemZero", PlaybackSync.playlistPresentation(item: 0) == nil)
        // Song numbers count songs only: a header at the top of the playlist doesn't shift them.
        let a = UUID(), b = UUID()
        let mixed = [PlaylistItem(kind: .header("Worship")), PlaylistItem(kind: .presentation(a)),
                     PlaylistItem(kind: .header("Response")), PlaylistItem(kind: .presentation(b))]
        check("lyrics.itemSkipsHeaders", PlaybackSync.nthPresentation(1, in: mixed) { _ in true } == a
              && PlaybackSync.nthPresentation(2, in: mixed) { _ in true } == b
              && PlaybackSync.nthPresentation(3, in: mixed) { _ in true } == nil)
        c.cancel()
        await wait(0.3)
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
    }
}
#endif
