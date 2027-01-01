// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import AppKit
import CoreImage
import AVFoundation
import Network
import SwiftUI

/// Regression checks: CUESCREENS_BUGFIXTEST=<report.json> (or 1, which
/// writes bugfix-report.json in the library) on a throwaway library (CUESCREENS_LIBRARY). Writes every
/// check as true or false plus "failed" (the names of the false ones), then quits.
@MainActor
enum BugfixSelfTest {
    static func runIfAsked() {
        let env = ProcessInfo.processInfo.environment
        // CUESCREENS_SCROLLTEST=<report.json> runs the playlist scrolling checks on their own, in under a minute.
        let scrollOnly = env["CUESCREENS_SCROLLTEST"] != nil
        guard let arg = env["CUESCREENS_SCROLLTEST"] ?? env["CUESCREENS_BUGFIXTEST"] else { return }
        let out = arg == "1" ? Store.shared.root.appendingPathComponent("bugfix-report.json").path : arg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            var r: [String: Any] = [:]
            func check(_ name: String, _ ok: Bool) { r[name] = ok }
            if scrollOnly {
                await playlistScroll(check)
                r["failed"] = r.filter { ($0.value as? Bool) == false }.map(\.key).sorted()
                if let d = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: URL(fileURLWithPath: out)) }
                NSApp.terminate(nil)
                return
            }
            await cuesFollowEdits(check)
            await playlistReorder(check)
            await clearStopsRuns(check)
            httpQuery(check)
            clearMediaKeepsAudio(check)
            lenientDecoding(check)
            replaceByName(check)
            storeFailures(check)
            await usageTest1018(check)
            slideMoves(check)
            slideNames(check)
            oneSlideOnly(check)
            editorMoves(check)
            await editorStaleClick(check)
            await bigEditor(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            namedFiles(check)
            backupsAndMedia(check)
            libraryLocation(check)
            songsWordsOnly(check)
            slideShowOnAnnouncementScreens(check)
            canvasHold(check)
            vocalFollower(check)
            renameInPlace(check)
            await softLoops(check)
            playheads(check)
            await stillFrames(check)
            editModeChanges(check)
            await securityGuards(check)
            await compatibility(check)
            churchPlan(check)
            await playlistsTab(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await proPresenterLibrary(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await proPresenterUpdates(check)
            streamLayout(check)
            markedNotes(check)
            churchUpdates(check)
            screenMenu(check)
            await cameraCues(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await chordEditor(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await playlistScroll(check)
            await settingsBelowTitleBar(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await stageText(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await adjustBox(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await streamWords(check)
            await displaysThatAreOff(check, pictures: URL(fileURLWithPath: out).deletingLastPathComponent())
            await LyricsLinkSelfTest.run(check)
            r["failed"] = r.filter { ($0.value as? Bool) == false }.map(\.key).sorted()
            Store.shared.saveNow()
            if let d = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) {
                try? d.write(to: URL(fileURLWithPath: out))
            }
            NSApp.terminate(nil)
        }
    }

    private static func slide(_ s: String) -> Slide { .text(s) }

    // Bug 1: the live cue stays on its slide when the presentation changes.
    private static func cuesFollowEdits(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let s1 = slide("one"), s2 = slide("two"), s3 = slide("three"), s4 = slide("four")
        let a = SlideGroup(name: "Verse", color: .white, slides: [s1, s2])
        let b = SlideGroup(name: "Chorus", color: .white, slides: [s3])
        let c = SlideGroup(name: "Bridge", color: .white, slides: [s4])
        var p = Presentation(name: "Bugfix Song", kind: .song, groups: [a, b, c])
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 3), source: "test")
        check("1.liveOnFour", live.currentSlide?.slide.id == s4.id)

        // A slide pasted before it moves it one later: the screens stay on "four".
        p.groups[0].slides.insert(slide("zero"), at: 0)
        store.update(p)
        check("1.pasteBefore.index", live.slide?.index == 4)
        check("1.pasteBefore.sameSlide", live.currentSlide?.slide.id == s4.id)

        // An arrangement putting the bridge first.
        let arr = Arrangement(name: "Bridge first", groupIDs: [c.id, a.id, b.id])
        p.arrangements = [arr]; p.arrangementID = arr.id
        store.update(p)
        check("1.arrangement.sameSlide", live.currentSlide?.slide.id == s4.id && live.slide?.index == 0)

        // A repeated group: the second Verse stays the second one when a slide is added to the chorus.
        let rep = Arrangement(name: "Repeat", groupIDs: [a.id, b.id, a.id])
        p.arrangements = [rep]; p.arrangementID = rep.id
        store.update(p)
        // Order: zero one two three zero one two; trigger the second "one" (index 5).
        live.perform(.triggerSlide(presentation: p.id, index: 5), source: "test")
        p.groups[1].slides.append(slide("three b"))
        store.update(p)
        let occ = store.presentation(p.id)?.occurrence(at: live.slide?.index ?? -1)
        check("1.repeat.secondOccurrence", live.currentSlide?.slide.id == s1.id && occ?.1 == 1 && live.slide?.index == 6)

        // The live slide deleted: the screens stay up (clamped), never blank.
        p.arrangementID = nil; p.arrangements = []
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 5), source: "test")   // "four", the last
        p.groups[2].slides.removeAll()
        store.update(p)
        check("1.deleted.stillShowing", live.currentSlide != nil)
        live.perform(.clear(.slide), source: "test")
    }

    // Bug 2: playlist item indexes follow their item when the playlist is reordered.
    private static func playlistReorder(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let songs = (0..<3).map { i in Presentation(name: "Reorder \(i)", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [slide("r\(i)")])]) }
        songs.forEach { store.update($0) }
        let pl = Playlist(name: "Bugfix Reorder", items: songs.map { PlaylistItem(kind: .presentation($0.id)) })
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = 2
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: 0), source: "test")
        check("2.liveOnItem2", live.slide?.itemIndex == 2)
        store.editShow { s in
            if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.move(fromOffsets: IndexSet(integer: 2), toOffset: 0) }
        }
        check("2.live.followsItem", live.slide?.itemIndex == 0 && live.slide?.presentationID == songs[2].id)
        check("2.ui.followsItem", ui.itemIndex == 0)
        check("2.focus.followsItem", live.focusItemIndex == 0)
        // Next goes on from the item's new place: item 1 (song 0).
        live.perform(.next, source: "test")
        check("2.next.fromNewPlace", live.slide?.itemIndex == 1 && live.slide?.presentationID == songs[0].id)
        live.perform(.clear(.slide), source: "test")
    }

    // Bug 3: Clear all stops a macro still waiting.
    private static func clearStopsRuns(_ check: (String, Bool) -> Void) async {
        let live = Live.shared
        live.perform(.hideStageMessage, source: "test")
        live.run([.wait(0.4), .stageMessage("late")])
        live.perform(.clearAll, source: "test")
        try? await Task.sleep(nanoseconds: 900_000_000)
        check("3.clearAll.stopsWaitingMacro", live.stageMessage == nil)

        live.run([.wait(0.3), .stageMessage("late logo")])
        live.perform(.clearToLogo, source: "test")
        try? await Task.sleep(nanoseconds: 700_000_000)
        check("3.clearToLogo.stopsWaitingMacro", live.stageMessage == nil)

        // A macro that clears goes on with its own next steps.
        live.run([.clearAll, .wait(0.2), .stageMessage("after")])
        try? await Task.sleep(nanoseconds: 600_000_000)
        check("3.selfClearingMacro.continues", live.stageMessage == "after")

        // An ordinary macro still runs to the end.
        live.run([.wait(0.2), .stageMessage("done")])
        try? await Task.sleep(nanoseconds: 600_000_000)
        check("3.ordinaryMacro.runs", live.stageMessage == "done")
        live.perform(.hideStageMessage, source: "test")
    }

    // Bug 5: "?=" and other empty pairs in a query.
    private static func httpQuery(_ check: (String, Bool) -> Void) {
        for (name, target) in [("5.equalsOnly", "/api/x?="), ("5.mixed", "/api/x?=&a=1&=b&c&&d=%20e"), ("5.ampOnly", "/v1/status?&")] {
            let raw = Data("GET \(target) HTTP/1.1\r\nHost: x\r\n\r\n".utf8)
            if case .complete(let req) = HTTPServer.parse(raw) {
                if name == "5.mixed" { check(name, req.query["a"] == "1" && req.query["c"] == "" && req.query["d"] == " e" && req.query[""] == nil) }
                else { check(name, req.query.isEmpty) }
            } else { check(name, false) }
        }
    }

    // Bug 10: clearing media leaves the music; "clear audio" is Stop music only.
    private static func clearMediaKeepsAudio(_ check: (String, Bool) -> Void) {
        let live = Live.shared
        check("10.parse.clearAudio", CommandParser.parse("clear audio") == [.stopAudio])
        check("10.parse.clearMusic", CommandParser.parse("clear music") == [.stopAudio])
        check("10.parse.clearMedia", CommandParser.parse("clear media") == [.clear(.media)])
        live.audio = MediaRef(path: "/tmp/cs-bugfix-none.mp3", kind: .audio, loop: false)   // a stand-in: nothing plays
        live.perform(.clear(.media), source: "test")
        check("10.clearMedia.keepsAudio", live.audio != nil)
        live.perform(.stopAudio, source: "test")
        check("10.stopAudio.stops", live.audio == nil)
    }

    // Bug 14: lenient decoders, and lists that skip only the bad entry.
    private static func lenientDecoding(_ check: (String, Bool) -> Void) {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let pid = UUID().uuidString, gid = UUID().uuidString
        let show = """
        {
          "playlists": [
            {"name": "Good", "items": [
              {"kind": {"presentation": {"_0": "\(pid)"}}},
              {"kind": {"hologram": {"_0": "x"}}},
              {"id": "\(UUID().uuidString)", "kind": {"header": {"_0": "Worship"}}, "color": {"r": 1, "g": 0, "b": 0}}
            ]},
            {"items": "not a list"},
            42
          ],
          "macros": [
            {"name": "Mixed", "actions": [{"clearAll": {}}, {"teleport": {}}, {"stageMessage": {"_0": "hi"}}]},
            {"actions": []}
          ],
          "screens": [{"name": "Front", "output": {"hologram": {}}}, {"name": "Side", "role": "stage"}],
          "looks": [{"name": "Stream", "screens": []}, {}],
          "timers": [{"name": "Walk in", "duration": 600}],
          "messages": [{"name": "Kids", "template": "{Name}"}],
          "mappings": [{"trigger": {"osc": {"_0": "/go"}}, "action": {"next": {}}}, {"trigger": {"osc": {"_0": "/x"}}}],
          "macroCollections": [{"name": "A", "items": ["\(UUID().uuidString)", "not a uuid"]}],
          "canvases": [{"name": "Wide"}]
        }
        """
        do {
            let s = try dec.decode(ShowConfig.self, from: Data(show.utf8))
            check("14.playlists.badOneSkipped", s.playlists.count == 2)
            check("14.playlistItems.badItemSkipped", s.playlists.first?.items.count == 2)
            check("14.playlist.defaultName", s.playlists.count > 1 && s.playlists[1].name == "Playlist" && s.playlists[1].items.isEmpty)
            check("14.rgba.alphaDefault", s.playlists.first?.items.last?.color?.a == 1)
            check("14.macro.unknownActionSkipped", s.macros.first?.actions.count == 2)
            check("14.macro.defaults", s.macros.count == 2 && s.macros[1].name == "Macro" && s.macros[0].color == .refresh)
            check("14.screen.unknownOutputIsNone", s.screens.first?.output == OutputTarget.none && s.screens.first?.width == 1920)
            check("14.screen.role", s.screens.count == 2 && s.screens[1].role == .stage)
            check("14.looks", s.looks.count == 2 && s.looks[1].name == "Look")
            check("14.timer.defaults", s.timers.first?.kind == .countdown && s.timers.first?.duration == 600 && s.timers.first?.allowsOverrun == true)
            check("14.message.defaults", s.messages.first?.box == MessageDef(name: "", template: "").box)
            check("14.mapping.missingActionSkipped", s.mappings.count == 1)
            check("14.collection.badIDSkipped", s.macroCollections.first?.items.count == 1)
        } catch {
            check("14.show.decodes", false)
        }
        let pres = """
        {"name": "Lenient", "groups": [
            {"id": "\(gid)", "name": "Chorus", "slides": [{"elements": [{"text": "hi"}]}, 7]},
            {"slides": "nope"},
            "garbage"
          ],
          "arrangements": [{"groupIDs": ["\(gid)", "bad"]}],
          "timeline": [{"slideID": "\(UUID().uuidString)", "time": 2.5}, {"time": 3}],
          "ccli": {"author": "Someone"},
          "otherTimings": {"x": {"cues": []}}
        }
        """
        do {
            let p = try dec.decode(Presentation.self, from: Data(pres.utf8))
            check("14.groups.badOneSkipped", p.groups.count == 2)
            check("14.group.colorDefault", p.groups.first?.color == SlideGroup.defaultColor(for: "Chorus"))
            check("14.slides.badOneSkipped", p.groups.first?.slides.count == 1)
            check("14.arrangement.lossyIDs", p.arrangements.first?.groupIDs.count == 1 && p.arrangements.first?.name == "Arrangement")
            check("14.timeline.occurrenceDefault", p.timeline.count == 1 && p.timeline.first?.occurrence == 0)
            check("14.ccli.partial", p.ccli.author == "Someone" && p.ccli.songNumber == "")
            check("14.storedTiming.fromMapDefault", p.otherTimings["x"]?.fromMap == false)
        } catch {
            check("14.presentation.decodes", false)
        }
        // Round trip: encoders unchanged, so what is written reads back the same.
        let m = MediaRef(path: "/tmp/a.mov", kind: .video, loop: false, muted: true)
        let back = (try? JSONEncoder().encode(m)).flatMap { try? JSONDecoder().decode(MediaRef.self, from: $0) }
        check("14.mediaRef.roundTrip", back == m)
        check("14.mediaRef.kindRequired", (try? JSONDecoder().decode(MediaRef.self, from: Data(#"{"path": "/x"}"#.utf8))) == nil)
        check("14.box.partial", (try? JSONDecoder().decode(Box.self, from: Data(#"{"x": 5}"#.utf8)))?.w == canvasSize.width)
        check("14.canvasPart.partial", (try? JSONDecoder().decode(CanvasPart.self, from: Data(#"{"w": 0.5}"#.utf8))) == CanvasPart(x: 0, y: 0, w: 0.5, h: 1))
        check("14.screenLook.lossyLayers", (try? JSONDecoder().decode(ScreenLook.self, from: Data(#"{"layers": ["slide", "holograms"]}"#.utf8)))?.layers == [.slide])
    }

    // Bug 18: saving a macro, message or timer again by name keeps its id.
    private static func replaceByName(_ check: (String, Bool) -> Void) {
        var list = [Macro(name: "A"), Macro(name: "B", actions: [.next])]
        let id = list[1].id
        AssistantTools.replaceByName(&list, Macro(name: "B", actions: [.previous]))
        check("18.macro.idKept", list.count == 2 && list[1].id == id && list[1].actions == [.previous])
        AssistantTools.replaceByName(&list, Macro(name: "C"))
        check("18.macro.newAppended", list.count == 3 && list[2].name == "C")
    }

    // Bugs 13 and 16: an unreadable show.json is never saved over; a failed save stays dirty and is reported.
    private static func storeFailures(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-bugfix-store-\(UUID().uuidString)")
        try? fm.createDirectory(at: root.appendingPathComponent("Presentations"), withIntermediateDirectories: true)
        let showFile = root.appendingPathComponent("show.json")
        let original = Data("{\"precious\": true}".utf8)
        try? original.write(to: showFile)
        try? fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: showFile.path)
        let s = Store(root: root)
        s.editShow { $0.playlists.append(Playlist(name: "Should not be saved")) }
        s.saveNow()
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: showFile.path)
        check("13.unreadable.locked", s.showFileLocked)
        check("13.unreadable.notOverwritten", (try? Data(contentsOf: showFile)) == original)
        check("13.unreadable.noStarterLibrary", s.presentations.isEmpty)

        // A presentation that can't be written (the folder read only) stays dirty and saves once it can.
        let dir = root.appendingPathComponent("Presentations")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        let p = Presentation(name: "Unsaved", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        let before = s.problems.count
        s.update(p)
        s.saveNow()
        let file = dir.appendingPathComponent("Unsaved.json")   // named as in the app
        check("16.failedSave.reported", s.problems.count > before && !fm.fileExists(atPath: file.path))
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        s.saveNow()
        check("16.failedSave.retried", fm.fileExists(atPath: file.path))
        try? fm.removeItem(at: root)
    }

    // Usage test: the connector keeps the operator's work on slides it did not change, connector
    // announcement loops step, a slide takes the screens from the announcements, Reopen Output Windows brings back
    // a closed window, and a stage box off the canvas is pulled back on.
    private static func usageTest1018(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        // update_presentation keeps spans, style and the element on an unchanged slide.
        var point1 = Slide.text("Roots grow in the dark")
        point1.elements[0].spans = [{ var t = TextSpan(text: "Roots"); t.bold = true; return t }(), TextSpan(text: " grow in the dark")]
        point1.elements[0].style = store.defaultTheme.text
        point1.notes = "kept notes"
        let elementID = point1.elements[0].id
        var point3 = Slide.text("Old words here")
        point3.elements[0].spans = [{ var t = TextSpan(text: "Old"); t.italic = true; return t }(), TextSpan(text: " words here")]
        let msg = Presentation(name: "Usage 1018 Message", kind: .message, groups: [
            SlideGroup(name: "Point 1", color: .white, slides: [point1]),
            SlideGroup(name: "Point 3", color: .white, slides: [point3])])
        store.update(msg)
        _ = await AssistantTools.run("update_presentation", ["presentation": msg.id.uuidString, "groups": [
            ["name": "Point 1", "slides": [["text": "Roots grow in the dark"]]],
            ["name": "Point 3", "slides": [["text": "Old words changed here"]]]]], confirm: { _ in true })
        let after = store.presentation(msg.id)
        let e1 = after?.groups.first?.slides.first?.elements.first
        check("15.update.unchanged.sameElement", e1?.id == elementID)
        check("15.update.unchanged.keepsSpans", e1?.spans?.first?.bold == true && e1?.spans?.first?.text == "Roots")
        check("15.update.unchanged.keepsStyle", e1?.style != nil)
        check("15.update.unchanged.keepsNotes", after?.groups.first?.slides.first?.notes == "kept notes")
        let e3 = after?.groups.last?.slides.first?.elements.first
        check("15.update.changed.newText", e3?.text == "Old words changed here")
        check("15.update.changed.spansFollow", e3?.spans?.first?.italic == true && e3?.spans?.first?.text == "Old"
              && e3?.spans.map { $0.map(\.text).joined() } == "Old words changed here")

        // create_presentation: an announcement loop with no times steps every 8 seconds.
        let made = await AssistantTools.run("create_presentation", ["name": "Usage 1018 Announcements", "kind": "announcement",
            "groups": [["name": "Cards", "slides": [["text": ""], ["text": ""], ["text": "", "auto_advance_seconds": 12.0]]]]],
            confirm: { _ in true })
        let ann = store.presentations.first { $0.name == "Usage 1018 Announcements" }
        let times = ann?.groups.first?.slides.map(\.autoAdvance) ?? []
        check("15.create.announcementLoops", ann?.loops == true && !made.isError)
        check("15.create.announcementTimed", times == [8, 8, 12])

        // A slide of another kind clears the announcements and the card it put on the media layer.
        if var a = ann {
            let card = MediaRef(path: "#203040", kind: .color)
            a.groups[0].slides[0].media = card
            store.update(a)
            live.perform(.clearAll, source: "test")
            live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
            check("15.announcement.up", live.announcement != nil && live.media != nil)
            live.perform(.triggerSlide(presentation: a.id, index: 1), source: "test")
            check("15.announcement.nextKeepsLayer", live.announcement?.index == 1)
            live.perform(.triggerSlide(presentation: msg.id, index: 0), source: "test")
            check("15.slide.clearsAnnouncement", live.announcement == nil && live.slide?.presentationID == msg.id)
            check("15.slide.clearsAnnouncementCard", live.media == nil)
            live.perform(.clearAll, source: "test")
        } else {
            check("15.announcement.up", false)
        }

        // One time for the whole presentation: every slide follows it, around and around.
        var rotating = Presentation(name: "Made-up slide show", kind: .other,
                                groups: [SlideGroup(name: "Group", color: SlideGroup.defaultColor(for: ""), slides: [.text("One"), .text("Two")])])
        rotating.groups[0].slides[0].autoAdvance = 3
        check("rotate.mixed", rotating.advanceMixed && rotating.advanceShared == nil)
        rotating.rotate(every: 10)
        check("rotate.everySlide", rotating.loops && !rotating.advanceMixed && rotating.advanceShared == 10
              && rotating.ordered().allSatisfy { rotating.advanceSeconds(for: $0.slide) == 10 })
        let kept = (try? JSONEncoder().encode(rotating)).flatMap { try? JSONDecoder().decode(Presentation.self, from: $0) }
        check("rotate.saved", kept?.advanceEvery == 10 && kept?.loops == true)
        var ownTime = rotating; ownTime.groups[0].slides[1].autoAdvance = 4
        check("rotate.ownTimeWins", ownTime.advanceSeconds(for: ownTime.groups[0].slides[1]) == 4 && ownTime.advanceOwnCount == 1)
        rotating.rotate(every: 0)
        check("rotate.off", !rotating.loops && rotating.advanceEvery == nil && rotating.advanceShared == nil)
        check("rotate.typed", RotateButton.seconds(from: "10 s") == 10 && RotateButton.seconds(from: "7,5") == 7.5
              && RotateButton.seconds(from: "ten") == nil && RotateButton.seconds(from: "-1") == nil)
        store.update(rotating)
        live.perform(.clearAll, source: "test")
        live.perform(.triggerSlide(presentation: rotating.id, index: 0), source: "test")
        check("rotate.waitsWhenOff", !live.slideWillAdvance)
        rotating.rotate(every: 0.5)
        store.update(rotating)                                   // set while its slide is live: starts right away
        check("rotate.startsLive", live.slideWillAdvance)
        var seen: [Int] = []
        for _ in 0..<60 where seen.count < 3 {
            if let i = live.slide?.index, seen.last != i { seen.append(i) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        check("rotate.goesAround", seen == [0, 1, 0])
        rotating.rotate(every: nil)
        store.update(rotating)
        check("rotate.stopsLive", !live.slideWillAdvance && live.slide?.presentationID == rotating.id)
        live.perform(.clearAll, source: "test")
        store.delete(rotating.id)

        // Reopen Output Windows brings back a window closed with its close button.
        if let i = store.show.screens.firstIndex(where: { $0.role == .audience }) {
            let sid = store.show.screens[i].id, name = store.show.screens[i].name, before = store.show.screens[i].output
            store.editShow { $0.screens[i].output = .window; $0.screens[i].enabled = true }
            live.showScreens = true
            OutputWindows.shared.sync()
            let w = NSApp.windows.first { $0.title == name && $0.frameAutosaveName == "Output-\(sid.uuidString)" }
            check("15.window.opened", w?.isVisible == true)
            w?.close()
            check("15.window.closed", w?.isVisible == false)
            OutputWindows.shared.sync(force: true)
            check("15.window.reopened", w?.isVisible == true)
            let c = w.map { $0.contentRect(forFrameRect: $0.frame) }
            check("15.window.screenShape", c.map { abs($0.width / $0.height - 16.0 / 9.0) < 0.02 } ?? false)
            store.editShow { $0.screens[i].output = before }
            OutputWindows.shared.sync()
        }

        // A stage box that runs off the canvas is pulled back on when the show loads.
        var show = store.show
        if !show.stageLayouts.isEmpty, !show.stageLayouts[0].items.isEmpty {
            show.stageLayouts[0].items[0].box = Box(x: 40, y: 40, w: 1920, h: 640)
            Defaults.repair(&show)
            let b = show.stageLayouts[0].items[0].box
            check("15.stage.boxOnCanvas", b.x + b.w <= 1920 && b.w == 1880)
        }
    }

    // Slides moved by hand. Songs move whole sections; everything else moves one slide.
    private static func slideMoves(_ check: (String, Bool) -> Void) {
        func names(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.label.isEmpty ? $0.group.name : $0.slide.label } }
        func words(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.elements.first?.text ?? "" } }
        let v = SlideGroup(name: "Verse", color: .white, slides: [slide("v1"), slide("v2")])
        let c = SlideGroup(name: "Chorus", color: .white, slides: [slide("c1"), slide("c2")])
        let b = SlideGroup(name: "Bridge", color: .white, slides: [slide("b1")])
        var song = Presentation(name: "Move Song", kind: .song, groups: [v, c, b])
        // Dragging v2 onto b1 (later): Verse lands after Bridge, both its slides together.
        check("209.song.later", song.moveSlides(from: 1, to: 4, arrangement: nil) && words(song) == ["c1", "c2", "b1", "v1", "v2"])
        // Dragging b1 onto c2 (earlier): Bridge lands before Chorus.
        check("209.song.earlier", song.moveSlides(from: 2, to: 1, arrangement: nil) && words(song) == ["b1", "c1", "c2", "v1", "v2"])
        check("209.song.sameSection", !song.moveSlides(from: 1, to: 2, arrangement: nil))
        // In an arrangement only that place moves; the groups as written stay put.
        let arr = Arrangement(name: "A", groupIDs: [v.id, c.id, v.id, c.id, b.id])
        song.arrangements = [arr]; song.arrangementID = arr.id
        let written = song.groups.map(\.id)
        check("209.song.arrangement", song.moveSlides(from: 8, to: 0, arrangement: arr.id)
              && words(song, arr.id) == ["b1", "v1", "v2", "c1", "c2", "v1", "v2", "c1", "c2"] && song.groups.map(\.id) == written)

        // A sermon in one group: a slide moves on its own.
        var sermon = Presentation(name: "Move Sermon", kind: .message, groups: [SlideGroup(name: "Sermon", color: .white, slides: (1...5).map { slide("s\($0)") })])
        check("209.message.later", sermon.moveSlides(from: 0, to: 3, arrangement: nil) && words(sermon) == ["s2", "s3", "s4", "s1", "s5"])
        check("209.message.earlier", sermon.moveSlides(from: 4, to: 0, arrangement: nil) && words(sermon) == ["s5", "s2", "s3", "s4", "s1"])
        // One-slide groups move whole and keep their names.
        var tmpl = Presentation(name: "Move Template", kind: .message, groups: ["Title", "Scripture", "Point 1"].map { SlideGroup(name: $0, color: .white, slides: [slide($0)]) })
        check("209.message.loneGroups", tmpl.moveSlides(from: 2, to: 0, arrangement: nil) && names(tmpl) == ["Point 1", "Title", "Scripture"] && tmpl.groups.count == 3)
        // A lone slide into a bigger group keeps its group's name as its label; the empty group goes.
        tmpl.groups[1].slides.append(slide("Title 2"))
        check("209.message.intoGroup", tmpl.moveSlides(from: 0, to: 2, arrangement: nil) && words(tmpl) == ["Title", "Title 2", "Point 1", "Scripture"]
              && names(tmpl)[2] == "Point 1" && tmpl.groups.count == 2)
        // Announcements move single slides too.
        var ann = Presentation(name: "Move Loop", kind: .announcement, groups: [SlideGroup(name: "Announcements", color: .white, slides: (1...3).map { slide("a\($0)") })])
        check("209.announcement", ann.moveSlides(from: 2, to: 0, arrangement: nil) && words(ann) == ["a3", "a1", "a2"])
    }

    // Slides named from the grid's menu: the slide's section changes, the play order never does.
    private static func slideNames(_ check: (String, Bool) -> Void) {
        func names(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.label.isEmpty ? $0.group.name : $0.slide.label } }
        func words(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.elements.first?.text ?? "" } }
        let orange = RGBA(hex: "#C05A20")!
        let v = SlideGroup(name: "Verse 1", color: .white, slides: (1...4).map { slide("v\($0)") })
        let c = SlideGroup(name: "Chorus", color: orange, slides: [slide("c1")])
        var song = Presentation(name: "Name Song", kind: .song, groups: [v, c])
        let arr = Arrangement(name: "A", groupIDs: [v.id, c.id, v.id])
        song.arrangements = [arr]
        let start = song, order = words(song, arr.id)

        // One slide out of the middle: the rest keep their name, and the arrangement plays the same slides.
        check("name.middle", song.nameSlide(v.slides[1].id, "Bridge") && names(song) == ["Verse 1", "Bridge", "Verse 1", "Verse 1", "Chorus"]
              && words(song, arr.id) == order && song.groups[1].color == SlideGroup.defaultColor(for: "Bridge"))
        // The next slide given the same name joins it.
        check("name.joins", song.nameSlide(v.slides[2].id, "Bridge") && song.groups.map(\.name) == ["Verse 1", "Bridge", "Verse 1", "Chorus"]
              && song.groups[1].slides.count == 2 && words(song, arr.id) == order)
        // Named back, the section is whole again.
        check("name.back", song.nameSlide(v.slides[1].id, "Verse 1") && song.nameSlide(v.slides[2].id, "Verse 1")
              && song.groups.map(\.slides) == start.groups.map(\.slides) && song.arrangements[0].groupIDs.count == 3 && words(song, arr.id) == order)
        // The last verse slide as Chorus takes the song's chorus color. The arrangement sings the verse again without
        // the chorus, so the two stay separate sections.
        song = start
        check("name.apart", song.nameSlide(v.slides[3].id, "chorus") && song.groups.count == 3 && song.groups[1].color == orange && words(song, arr.id) == order)
        // The first slide, and a name nobody listed.
        song = start
        check("name.first", song.nameSlide(v.slides[0].id, "  Shout ") && names(song).prefix(2) == ["Shout", "Verse 1"] && words(song, arr.id) == order)
        // A slide alone in its section renames it, and the whole section can be renamed at once.
        song = start
        check("name.lone", song.nameSlide(c.slides[0].id, "Tag") && song.groups.count == 2 && song.groups[1].id == c.id && song.groups[1].name == "Tag")
        check("name.section", song.nameSection(of: v.slides[2].id, "Verse 2") && song.groups.count == 2 && song.groups[0].name == "Verse 2"
              && song.groups[0].color == .white)
        // A label of its own gives way to the picked name; an empty name or the same one changes nothing.
        song = start
        song.groups[0].slides[1].label = "From import"
        check("name.label", song.nameSlide(v.slides[1].id, "Verse 1") && names(song) == names(start) && song.groups.count == 2)
        check("name.nothing", !song.nameSlide(v.slides[1].id, "Verse 1") && !song.nameSlide(v.slides[1].id, " ") && !song.nameSlide(UUID(), "Tag"))

        // From the menu, through the library.
        Store.shared.update(start)
        SlideNaming(presentationID: start.id, slideID: v.slides[1].id, whole: false, text: "Bridge").apply()
        check("name.saved", Store.shared.presentation(start.id).map { names($0)[1] } == "Bridge")
        Store.shared.delete(start.id)
    }

    // Delete and Disable change the slide that was clicked, not every time its section is sung.
    private static func oneSlideOnly(_ check: (String, Bool) -> Void) {
        func words(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.elements.first?.text ?? "" } }
        func off(_ p: Presentation, _ a: UUID? = nil) -> [Int] { p.playOrder(a).filter { !$0.slide.enabled }.map(\.index) }
        let v = SlideGroup(name: "Verse", color: .white, slides: [slide("v1")])
        let c = SlideGroup(name: "Chorus", color: .white, slides: [slide("c1"), slide("c2")])
        var song = Presentation(name: "One Slide Song", kind: .song, groups: [v, c])
        let arr = Arrangement(name: "A", groupIDs: [c.id, v.id, c.id, c.id]), other = Arrangement(name: "B", groupIDs: [v.id, c.id])
        song.arrangements = [arr, other]; song.arrangementID = arr.id
        // Order: c1 c2 v1 c1 c2 c1 c2, each slide timed at its place.
        var count: [UUID: Int] = [:]
        for s in song.ordered() { song.timeline.append(SlideCue(slideID: s.slide.id, occurrence: count[s.slide.id, default: 0], time: Double(s.index))); count[s.slide.id, default: 0] += 1 }
        let start = song

        check("spot.disableOne", song.toggleSlide(at: 3, arrangement: arr.id) != nil && off(song, arr.id) == [3] && words(song, arr.id) == words(start, arr.id)
              && off(song, other.id).isEmpty)
        check("spot.disableTimes", song.timedOrder().map(\.index) == Array(0...6) && song.timedOrder().map(\.time) == (0...6).map(Double.init))
        // Its section is its own now, so turning it back on adds nothing.
        check("spot.enable", song.toggleSlide(at: 3, arrangement: arr.id) != nil && off(song, arr.id).isEmpty && song.groups.count == 3)

        song = start
        check("spot.deleteOne", song.deleteSlide(at: 3, arrangement: arr.id) != nil && words(song, arr.id) == ["c1", "c2", "v1", "c2", "c1", "c2"]
              && words(song, other.id) == ["v1", "c1", "c2"])
        check("spot.deleteTimes", song.timedOrder().map(\.time) == [0, 1, 2, 4, 5, 6] && song.timedOrder().map(\.index) == Array(0...5))
        // Alone in a section another arrangement sings: only this place goes.
        song = start
        check("spot.deleteLone", song.deleteSlide(at: 2, arrangement: arr.id) != nil && words(song, arr.id) == ["c1", "c2", "c1", "c2", "c1", "c2"]
              && words(song, other.id) == ["v1", "c1", "c2"] && song.groups.count == 2)
        // Sung once, or groups as written: the slide itself, and no copies.
        var plain = Presentation(name: "Plain", kind: .song, groups: [v, c])
        check("spot.plain", plain.toggleSlide(at: 1, arrangement: nil) != nil && off(plain) == [1] && plain.deleteSlide(at: 0, arrangement: nil) != nil
              && words(plain) == ["c1", "c2"] && plain.groups.count == 1)
        check("spot.none", plain.deleteSlide(at: 9, arrangement: nil) == nil)

        // Live on the last chorus while an earlier one changes: the live slide stays the same one.
        let store = Store.shared, live = Live.shared
        store.update(start)
        live.perform(.triggerSlide(presentation: start.id, index: 5), source: "test")
        SlideClipboard.toggleEnabled(at: 3, slide: c.slides[0].id, arrangement: arr.id, in: start.id)
        check("spot.liveDisable", live.slide?.index == 5 && live.currentSlide?.slide.enabled == true)
        let now = store.presentation(start.id)?.ordered()[safe: 3]?.slide.id ?? UUID()
        SlideClipboard.delete(at: 3, slide: now, arrangement: arr.id, in: start.id)
        check("spot.liveDelete", live.slide?.index == 4 && live.currentSlide?.slide.id == c.slides[0].id)
        // The place no longer holds that slide: nothing happens.
        let before = store.presentation(start.id).map { words($0, arr.id) }
        SlideClipboard.delete(at: 3, slide: now, arrangement: arr.id, in: start.id)
        check("spot.stale", store.presentation(start.id).map { words($0, arr.id) } == before)
        live.perform(.clear(.slide), source: "test")
        store.delete(start.id)
    }

    // The editor moves any slide to any place, in its own section or another.
    private static func editorMoves(_ check: (String, Bool) -> Void) {
        func words(_ p: Presentation) -> [[String]] { p.groups.map { $0.slides.map { $0.elements.first?.text ?? "" } } }
        let v = SlideGroup(name: "Verse", color: .white, slides: [slide("v1"), slide("v2")])
        let c = SlideGroup(name: "Chorus", color: .white, slides: [slide("c1"), slide("c2")])
        let b = SlideGroup(name: "Bridge", color: .white, slides: [slide("b1")])
        let start = Presentation(name: "Editor Move Song", kind: .song, groups: [v, c, b])
        var p = start
        check("move.otherSection", p.moveSlide(c.slides[1].id, toSection: v.id, before: v.slides[1].id) && words(p) == [["v1", "c2", "v2"], ["c1"], ["b1"]])
        check("move.takesName", p.groups[0].slides[1].label.isEmpty)
        p = start
        check("move.within", p.moveSlide(v.slides[1].id, toSection: v.id, before: v.slides[0].id) && words(p)[0] == ["v2", "v1"])
        check("move.withinToEnd", p.moveSlide(v.slides[1].id, toSection: v.id, before: nil) && words(p)[0] == ["v1", "v2"])
        // The last slide out leaves an empty section, which takes one again.
        check("move.leavesEmpty", p.moveSlide(b.slides[0].id, toSection: c.id, before: nil) && words(p) == [["v1", "v2"], ["c1", "c2", "b1"], []])
        check("move.intoEmpty", p.moveSlide(v.slides[0].id, toSection: b.id, before: nil) && words(p) == [["v2"], ["c1", "c2", "b1"], ["v1"]])
        // Onto itself, where it already is, or a place that is gone: nothing.
        p = start
        check("move.nothing", !p.moveSlide(c.slides[0].id, toSection: c.id, before: c.slides[0].id) && !p.moveSlide(c.slides[0].id, toSection: c.id, before: c.slides[1].id)
              && !p.moveSlide(c.slides[1].id, toSection: c.id, before: nil) && !p.moveSlide(c.slides[0].id, toSection: UUID(), before: nil)
              && !p.moveSlide(c.slides[0].id, toSection: v.id, before: b.slides[0].id) && words(p) == words(start))
        // Holding near an edge scrolls that way, faster further out; the middle holds still.
        check("move.scrolls", EditorSlideDrag.step(300, length: 600) == 0 && EditorSlideDrag.step(10, length: 600) < 0 && EditorSlideDrag.step(595, length: 600) > 0
              && EditorSlideDrag.step(2, length: 600) < EditorSlideDrag.step(20, length: 600))
    }

    // A click on a slide that reaches the editor's slide list after the song got shorter, before the list is redrawn. The
    // list held each section by its place, so this quit the app.
    private static func editorStaleClick(_ check: (String, Bool) -> Void) async {
        let v = SlideGroup(name: "Verse", color: .white, slides: [slide("v1"), slide("v2")])
        let c = SlideGroup(name: "Chorus", color: .white, slides: [slide("c1")])
        final class Held { var song = Presentation(name: "Stale Click Song"); var group: UUID?; var slide: UUID? }
        for horizontal in [true, false] {
            let held = Held()
            held.song.groups = [v, c]
            let size = CGSize(width: horizontal ? 700 : 240, height: horizontal ? 128 : 600)
            // Plain storage, so nothing tells the list to redraw: it still shows what is gone.
            let rail = SlideThumbRail(presentation: Binding(get: { held.song }, set: { held.song = $0 }),
                                      groupID: Binding(get: { held.group }, set: { held.group = $0 }),
                                      slideID: Binding(get: { held.slide }, set: { held.slide = $0 }),
                                      theme: Store.shared.defaultTheme, horizontal: horizontal)
                .frame(width: size.width, height: size.height)
            let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = PressableView(rootView: AnyView(rail))
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            try? await Task.sleep(nanoseconds: 500_000_000)
            func click(_ at: NSPoint) async {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
                        w.sendEvent(e)
                    }
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                try? await Task.sleep(nanoseconds: 500_000_000)     // past the wait for a double click
            }
            // The chorus: after two 135 wide slides across, or below two 124 high ones. Then the verse's first.
            let chorus = horizontal ? NSPoint(x: 14 + 135 * 2 + 6 + 14 + 60, y: 128 - 70) : NSPoint(x: 120, y: 600 - 370)
            let verse = horizontal ? NSPoint(x: 70, y: 128 - 70) : NSPoint(x: 120, y: 600 - 90)
            let name = horizontal ? "strip" : "list"
            await click(chorus)
            check("stale.\(name)Picks", held.group == c.id && held.slide == c.slides[0].id)
            await click(verse)
            check("stale.\(name)PicksFirst", held.group == v.id && held.slide == v.slides[0].id)
            held.song.groups = [v]
            await click(chorus)
            check("stale.\(name)Gone", held.group == v.id && held.slide == v.slides[0].id)
            w.close()
        }

        // One item of a list by its id: a longer or shorter list never gives another item, or none.
        var groups = [v, c]
        let chorus = Binding(get: { groups }, set: { groups = $0 }).byID(c)
        groups.remove(at: 0)
        chorus.wrappedValue.name = "Chorus 1"
        let renamed = groups.map(\.name) == ["Chorus 1"]
        groups = [v]
        chorus.wrappedValue.name = "Gone"
        check("stale.byID", renamed && groups == [v] && chorus.wrappedValue.id == c.id)

        // Copying and deleting from the list's menu, and which slide it goes to next.
        var p = Presentation(name: "Menu Song", groups: [v, c])
        let copy = p.duplicateSlide(v.slides[0].id)
        check("stale.duplicate", copy != nil && p.groups[0].slides.map(\.id) == [v.slides[0].id, copy, v.slides[1].id] && p.duplicateSlide(UUID()) == nil)
        p.groups = [v, c]
        let next = p.deleteSlide(v.slides[0].id), last = p.deleteSlide(v.slides[1].id), none = p.deleteSlide(c.slides[0].id)
        check("stale.delete", next == v.slides[1].id && last == c.slides[0].id && none == nil && p.groups.map(\.slides.count) == [0, 0])
    }

    // The slide editor that fills the window, with every option in tabs on its right.
    private static func bigEditor(_ check: (String, Bool) -> Void, pictures: URL) async {
        let store = Store.shared, ui = UIState.shared
        let words = SlideElement(text: "Lanterns on the hill"), box = SlideElement(kind: .shape, box: Box(x: 100, y: 100, w: 300, h: 200))
        // Picking something opens its options, but not over a tab that is being worked in.
        check("tabs.pickShowsObject", EditorTab.slide.afterPicking([words.id]) == .object && EditorTab.all.afterPicking([words.id]) == .object)
        check("tabs.pickStays", EditorTab.media.afterPicking([words.id]) == .media && EditorTab.build.afterPicking([words.id]) == .build
              && EditorTab.actions.afterPicking([words.id]) == .actions && EditorTab.slide.afterPicking([]) == .slide)
        // The Object tab: the one picked, or the only one there is.
        var one = Slide(elements: [words]), two = Slide(elements: [words, box])
        check("tabs.object", EditorTabs.shown(one, [])?.id == words.id && EditorTabs.shown(two, []) == nil
              && EditorTabs.shown(two, [box.id])?.id == box.id && EditorTabs.shown(two, [words.id, box.id]) == nil)
        // A control still on screen after its object is deleted neither crashes nor changes another object.
        let bound = EditorTabs.element(words, in: Binding(get: { two }, set: { two = $0 }))
        bound.wrappedValue.text = "Rivers made of glass"
        let typed = two.elements[0].text == "Rivers made of glass"
        two.elements.remove(at: 0)
        bound.wrappedValue.text = "Gone"
        check("tabs.boundByID", typed && two.elements == [box] && bound.wrappedValue.id == words.id)

        // It has the window only while slides are edited, and gives it back.
        let was = (ui.editing, ui.presentationID, ui.selectedSlideID, ui.itemIndex, ui.mode, ui.editorCompact)
        let tabWas = UserDefaults.standard.string(forKey: "editorTab")
        one.notes = "Hold here"
        var song = Presentation(name: "Made-up lantern song", groups: [
            SlideGroup(name: "Verse 1", color: SlideGroup.defaultColor(for: "Verse"), slides: [one, two]),
            SlideGroup(name: "Chorus", color: SlideGroup.defaultColor(for: "Chorus"), slides: [.text("Rivers made of glass\nrunning to the morning")])])
        song.arrangements = [Arrangement(name: "Sunday", groupIDs: song.groups.map(\.id))]
        song.arrangementID = song.arrangements[0].id
        store.update(song)
        ui.mode = .program; ui.editorCompact = false; ui.editing = false
        let before = ui.editorFillsWindow
        SlideGrid.openEditor(song.id, slide: one.id, item: nil, ui: ui)
        let opened = ui.editorFillsWindow
        ui.editorCompact = true
        let small = ui.editorFillsWindow
        ui.editorCompact = false
        ui.openChords(song.id, slide: one.id)
        let chords = ui.editorFillsWindow
        ui.closeChords()
        let back = ui.editorFillsWindow
        check("editor.fillsWindow", !before && opened && !small && !chords && back)
        for tab in EditorTab.allCases {
            UserDefaults.standard.set(tab.rawValue, forKey: "editorTab")
            ui.selectedSlideID = one.id
            await picture(EditorView(presentationID: song.id).foregroundStyle(Signal.ink).font(Signal.body).tint(Signal.accent),
                          CGSize(width: 1500, height: 900), pictures.appendingPathComponent("editor_big_\(tab.rawValue).png"))
        }
        // The smallest the window goes: nothing in the tools above the slide may be cut off.
        UserDefaults.standard.set(EditorTab.object.rawValue, forKey: "editorTab")
        await picture(EditorView(presentationID: song.id).foregroundStyle(Signal.ink).font(Signal.body).tint(Signal.accent),
                      CGSize(width: 1180, height: 640), pictures.appendingPathComponent("editor_big_smallest.png"))
        check("editor.changesNothing", store.presentation(song.id)?.groups == song.groups)
        ui.editing = false
        check("editor.givesWindowBack", !ui.editorFillsWindow)
        await bigOverlayEditor(check, song: song.id, pictures: pictures)
        UserDefaults.standard.set(tabWas, forKey: "editorTab")
        ui.presentationID = was.1; ui.selectedSlideID = was.2; ui.itemIndex = was.3; ui.mode = was.4; ui.editorCompact = was.5; ui.editing = was.0
        store.delete(song.id)
    }

    // An overlay opens in the same big editor, with the other overlays beside it, and Done goes back to where it was opened.
    private static func bigOverlayEditor(_ check: (String, Bool) -> Void, song: UUID, pictures: URL) async {
        let store = Store.shared, ui = UIState.shared
        let props = store.show.props, collections = store.show.propCollections
        let tabWas = UserDefaults.standard.string(forKey: "overlayEditorTab")
        let logo = Prop(name: "Made-up logo", elements: [SlideElement(text: "Lantern Church", box: Box(x: 200, y: 760, w: 900, h: 200))])
        let bug = Prop(name: "Corner square", elements: [SlideElement(kind: .shape, box: Box(x: 1500, y: 80, w: 300, h: 300))])
        let set = ItemCollection(name: "Made-up set", items: [logo.id, bug.id])
        store.editShow { $0.props = [logo, bug]; $0.propCollections = [set] }

        ui.editorCompact = true; ui.editing = false
        ui.openOverlay(logo.id, collection: set.id)
        let opened = ui.editorFillsWindow && ui.editing && ui.editingOverlay == logo.id && ui.overlayCollection == set.id
        ui.closeOverlay()
        check("overlay.fillsWindow", opened && !ui.editing && ui.editingOverlay == nil && !ui.editorFillsWindow)
        ui.presentationID = song; ui.editing = true
        ui.openOverlay(bug.id)
        ui.openOverlay(logo.id)         // another one, without closing the first
        ui.closeOverlay()
        check("overlay.backToSlideEditor", ui.editing && ui.editingOverlay == nil && ui.presentationID == song)

        // Edits go to their own overlay, and nowhere once it is deleted.
        let slide = OverlayEditorView.slide(logo)
        slide.wrappedValue.elements[0].text = "Lantern Hill"
        check("overlay.editsItsOwn", store.show.props.first?.elements.first?.text == "Lantern Hill" && store.show.props.last == bug)
        var copy: UUID?
        store.editShow { copy = OverlayTools.duplicate(logo.id, collection: set.id, in: &$0) }
        check("overlay.duplicate", copy != nil && store.show.props.map(\.id) == [logo.id, copy, bug.id]
              && store.show.propCollections.first?.items == [logo.id, copy, bug.id].compactMap { $0 })
        let list = store.show.props
        check("overlay.neighbor", OverlayEditorView.neighbor(of: logo.id, in: list) == copy && OverlayEditorView.neighbor(of: bug.id, in: list) == copy
              && OverlayEditorView.neighbor(of: bug.id, in: [bug]) == nil)
        if let copy { OverlayTools.delete(copy) }

        ui.openOverlay(logo.id, collection: set.id)
        let before = store.show.props
        for tab in OverlayEditorView.Tab.allCases {
            UserDefaults.standard.set(tab.rawValue, forKey: "overlayEditorTab")
            await picture(OverlayEditorView().foregroundStyle(Signal.ink).font(Signal.body).tint(Signal.accent),
                          CGSize(width: 1500, height: 900), pictures.appendingPathComponent("editor_overlay_\(tab.rawValue).png"))
        }
        check("overlay.changesNothing", store.show.props == before)
        OverlayTools.delete(logo.id)
        slide.wrappedValue.elements = []
        check("overlay.boundByID", store.show.props == [bug])

        ui.editing = false
        UserDefaults.standard.set(tabWas, forKey: "overlayEditorTab")
        store.editShow { $0.props = props; $0.propCollections = collections }
    }

    // Presentation files are named as in the app, follow renames, number duplicates, and old id names are renamed.
    private static func namedFiles(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-bugfix-names-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("Presentations")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data("{}".utf8).write(to: root.appendingPathComponent("show.json"))
        func files() -> Set<String> { Set(((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") }) }
        // An old library: a file named by id.
        let old = Presentation(name: "Way Maker", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(old).write(to: dir.appendingPathComponent("\(old.id.uuidString).json"))
        let s = Store(root: root)
        check("212.migrated", files() == ["Way Maker.json"] && s.presentation(old.id) != nil)
        // Same name twice, and names Finder can't take.
        let twin = Presentation(name: "Way Maker", groups: [])
        let odd = Presentation(name: "AM/PM: Welcome", groups: [])
        s.update(twin); s.update(odd); s.saveNow()
        check("212.duplicateNumbered", files() == ["Way Maker.json", "Way Maker 2.json", "AM-PM- Welcome.json"])
        // A rename moves the file; a change of capitals only keeps one file.
        var r = s.presentation(old.id)!; r.name = "Way Maker (Live)"; s.update(r); s.saveNow()
        check("212.renamed", files() == ["Way Maker (Live).json", "Way Maker 2.json", "AM-PM- Welcome.json"])
        r.name = "way maker (live)"; s.update(r); s.saveNow()
        check("212.caseOnly", files().count == 3 && files().contains("way maker (live).json"))
        // Reopened: same names, nothing renamed, everything there.
        let again = Store(root: root)
        check("212.stable", files().count == 3 && again.presentations.count == 3 && again.presentation(twin.id) != nil)
        try? fm.removeItem(at: root)
    }


    // Data-only backups that restore (and undo), and missing media found, relinked and moved.
    private static func backupsAndMedia(_ check: (String, Bool) -> Void) {
        let store = Store.shared, fm = FileManager.default
        let keep = Presentation(name: "Backup Keeper", groups: [SlideGroup(name: "V", color: .white, slides: [.text("k")])])
        store.update(keep)
        guard let dest = Backups.shared.backUp(note: "test") else { check("213.backup.made", false); return }
        check("213.backup.made", fm.fileExists(atPath: dest.appendingPathComponent("show.json").path)
              && fm.fileExists(atPath: dest.appendingPathComponent("Presentations/Backup Keeper.json").path))
        check("213.backup.noMedia", !fm.fileExists(atPath: dest.appendingPathComponent("Media").path))
        // Something added after the backup goes when it is restored, and comes back with undo.
        let later = Presentation(name: "Made After Backup", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        store.update(later)
        if let e = Backups.shared.entries.first(where: { $0.folder.lastPathComponent == dest.lastPathComponent }) {
            try? Backups.shared.restore(e)
        }
        check("213.restore", store.presentation(later.id) == nil && store.presentation(keep.id) != nil)
        store.undo()
        check("213.restore.undo", store.presentation(later.id) != nil)
        check("213.backups.kept", fm.fileExists(atPath: dest.appendingPathComponent("show.json").path) && Backups.shared.entries.count >= 2)

        // Missing media: a slide's file deleted, found missing, relinked; a file moved in from a temporary place.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-media-\(UUID().uuidString)")
        let other = tmp.appendingPathComponent("Media Folder")
        try? fm.createDirectory(at: other, withIntermediateDirectories: true)
        let a = tmp.appendingPathComponent("bg.png"), b = other.appendingPathComponent("bg found.png")
        try? Data([1]).write(to: a); try? Data([2]).write(to: b)
        var slide = Slide.text("m"); slide.media = MediaRef(path: a.path, kind: .image)
        let p = Presentation(name: "Media Check", groups: [SlideGroup(name: "V", color: .white, slides: [slide])])
        store.update(p)
        try? fm.removeItem(at: a)
        let miss = MediaCheck.missing()
        check("213.missing.found", miss.contains { $0.path == a.path && $0.usedBy.contains("Media Check") })
        MediaCheck.relink(a.path, to: b.path)
        check("213.relinked", store.presentation(p.id)?.groups.first?.slides.first?.media?.path == b.path
              && !MediaCheck.missing().contains { $0.path == a.path })
        let moved = try? MediaCheck.move(b.path, into: tmp)
        check("213.moved", moved.map { fm.fileExists(atPath: $0) && store.presentation(p.id)?.groups.first?.slides.first?.media?.path == $0 } ?? false
              && !fm.fileExists(atPath: b.path))
        try? fm.removeItem(at: tmp)
    }


    // Moving a library copies its own files; a move lands in the folder or a CueScreens folder in it;
    // the lock tells another Mac (recent) from a stale one or a copy here that has quit.
    private static func libraryLocation(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-libloc-\(UUID().uuidString)")
        let src = tmp.appendingPathComponent("src"), empty = tmp.appendingPathComponent("empty"), busy = tmp.appendingPathComponent("busy")
        for d in [src.appendingPathComponent("Presentations"), src.appendingPathComponent("Media"), empty, busy] { try? fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try? Data("{}".utf8).write(to: src.appendingPathComponent("show.json"))
        try? Data("{}".utf8).write(to: src.appendingPathComponent("Presentations/Song.json"))
        try? Data([1]).write(to: busy.appendingPathComponent("other file.txt"))
        check("214.isLibrary", LibraryLocation.isLibrary(src) && !LibraryLocation.isLibrary(empty))
        check("214.target.empty", LibraryLocation.moveTarget(in: empty) == empty)
        check("214.target.busy", LibraryLocation.moveTarget(in: busy) == busy.appendingPathComponent(LibraryLocation.folderName))
        let dest = LibraryLocation.moveTarget(in: busy)
        try? LibraryLocation.copyLibrary(from: src, to: dest)
        check("214.copied", LibraryLocation.isLibrary(dest) && fm.fileExists(atPath: dest.appendingPathComponent("Presentations/Song.json").path)
              && fm.fileExists(atPath: src.appendingPathComponent("show.json").path))
        func hold(_ host: String, _ pid: Int32, _ ago: Double) {
            let o: [String: Any] = ["host": host, "pid": Int(pid), "at": Date().timeIntervalSince1970 - ago]
            try? JSONSerialization.data(withJSONObject: o).write(to: src.appendingPathComponent(LibraryLock.name))
        }
        hold("Another Mac", 123, 30)
        check("214.lock.otherMac", LibraryLock.otherHolder(src)?.host == "Another Mac")
        hold("Another Mac", 123, 600)
        check("214.lock.stale", LibraryLock.otherHolder(src) == nil)
        hold(LibraryLock.host, 999_999, 5)
        check("214.lock.quitHere", LibraryLock.otherHolder(src) == nil)
        hold(LibraryLock.host, getpid(), 5)
        check("214.lock.mine", LibraryLock.otherHolder(src) == nil)
        try? fm.removeItem(at: tmp)
    }


    // A screen set to words only for songs leaves out the media layer while a song is live, not otherwise.
    private static func songsWordsOnly(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared
        guard let screen = store.show.screens.first, let li = store.show.looks.firstIndex(where: { $0.id == store.currentLook.id }) else {
            check("218.setup", false); return
        }
        let before = store.show.looks[li]
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media, .slide], songsWordsOnly: true) }
        let song = Presentation(name: "Key Song", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("la")])])
        let other = Presentation(name: "Key Graphic", kind: .other, groups: [SlideGroup(name: "G", color: .white, slides: [.text("")])])
        store.update(song); store.update(other)
        live.perform(.triggerSlide(presentation: other.id, index: 0), source: "test")
        check("218.other.media", store.liveLook(for: screen.id).layers.contains(.media))
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        let l = store.liveLook(for: screen.id)
        check("218.song.wordsOnly", !l.layers.contains(.media) && l.layers.contains(.slide))
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media, .slide]) }
        check("218.off.media", store.liveLook(for: screen.id).layers.contains(.media))
        live.perform(.clear(.slide), source: "test")
        store.editShow { $0.looks[li] = before }
    }


    // A screen that shows media and announcements but not slides (the stream before a service) shows every slide of a
    // slide show that goes around, whether its picture is the slide's media or placed on the slide.
    private static func slideShowOnAnnouncementScreens(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared
        guard let screen = store.show.screens.first(where: { $0.role == .audience }),
              let li = store.show.looks.firstIndex(where: { $0.id == store.currentLook.id }) else {
            check("rotate.stream.setup", false); return
        }
        let before = store.show.looks[li]
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media, .announcements], themeID: Defaults.lowerThirdThemeID) }
        live.perform(.clearAll, source: "test")
        let onMedia = Slide(media: MediaRef(path: "#203040", kind: .color))
        let placed = Slide(elements: [SlideElement(kind: .media, box: Box(x: 0, y: 0, w: 1920, h: 1080), media: MediaRef(path: "#405060", kind: .color))])
        var p = Presentation(name: "Made-up walk-in", kind: .other, groups: [SlideGroup(name: "Group", color: .white, slides: [onMedia, placed])])
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 1), source: "test")
        check("rotate.stream.notASlideShow", OverlaySnapshot.take(screenID: screen.id).slide == nil)
        p.rotate(every: 30)
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 0), source: "test")
        check("rotate.stream.media", MediaRouting.main(for: screen, look: store.liveLook(for: screen.id))?.path == "#203040")
        live.perform(.triggerSlide(presentation: p.id, index: 1), source: "test")
        let shown = OverlaySnapshot.take(screenID: screen.id).slide
        check("rotate.stream.placedPicture", shown?.slide.id == placed.id && shown?.slide.elements.first?.media?.path == "#405060")
        check("rotate.stream.whole", shown?.lowerThird == nil && shown?.theme.id != Defaults.lowerThirdThemeID)
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media]) }
        check("rotate.stream.mediaOnly", OverlaySnapshot.take(screenID: screen.id).slide == nil)
        live.perform(.clearAll, source: "test")
        store.delete(p.id)
        store.editShow { $0.looks[li] = before }
    }


    // A canvas video with no frame yet holds its change back (no dissolve over black), for at most 2.5 s.
    private static func canvasHold(_ check: (String, Bool) -> Void) {
        var t = FrameCompositor.LayerTrack()
        let canvas = MediaCanvas(name: "Test LED")
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        t.set(key: "old", picture: .still(red), transition: .cut, now: 0)
        t.set(key: "new", picture: .canvas(.loop("/nonexistent/never-ready-\(UUID().uuidString).mp4"), canvas, CanvasPart()),
              transition: Transition(kind: .dissolve, duration: 1), now: 10)
        t.holdUntilReady(10.6)
        check("219.held", t.entries.count == 2 && t.entries[1].start == 10.6 && t.progress(t.entries[1], 10.6) == 0)
        t.holdUntilReady(13)
        check("219.gaveUp", t.entries[1].start == 10.6)
        var s = FrameCompositor.LayerTrack()
        s.set(key: "a", picture: .still(red), transition: .cut, now: 0)
        s.set(key: "b", picture: .still(red), transition: Transition(kind: .dissolve, duration: 1), now: 10)
        s.holdUntilReady(10.5)
        check("219.stillNotHeld", s.entries[1].start == 10)
    }


    // The vocal follower's rules, with heard words and no audio.
    // Soft loops. Off, a file plays as it is; a made copy is FADE shorter, the source's size, and its last
    // frame leads into its first (Beach Waves 3, 1080p, where this Mac has it).
    private static func softLoops(_ check: (String, Bool) -> Void) async {
        // A clip named through a linked folder is the same clip.
        do {
            let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent("softloop-link-\(UUID().uuidString.prefix(6))")
            let real = base.appendingPathComponent("Real"), link = base.appendingPathComponent("Link")
            try? fm.createDirectory(at: real, withIntermediateDirectories: true)
            fm.createFile(atPath: real.appendingPathComponent("clip.mov").path, contents: Data([0]))
            try? fm.createSymbolicLink(at: link, withDestinationURL: real)
            check("237.linkedFolder", SoftLoop.canonical(link.appendingPathComponent("clip.mov").path) == SoftLoop.canonical(real.appendingPathComponent("clip.mov").path))
            try? fm.removeItem(at: base)
        }
        // A looping background clip to test with: CUESCREENS_SOFTLOOP_CLIP=<path to a .mov or .mp4>; skipped without one.
        let src = NSString(string: ProcessInfo.processInfo.environment["CUESCREENS_SOFTLOOP_CLIP"] ?? "~/Movies/softloop-test.mov").expandingTildeInPath
        check("232.offPlaysOriginal", SoftLoop.shared.playablePath(src) == src)
        guard FileManager.default.fileExists(atPath: src) else { check("232.skippedNoClip", true); return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("softloop-test-\(UUID().uuidString).mp4")
        let ok = await SoftLoop.makeSoftLoop(src: URL(fileURLWithPath: src), out: out, fade: SoftLoop.fade)
        check("232.made", ok)
        guard ok else { return }
        let a = AVURLAsset(url: URL(fileURLWithPath: src)), b = AVURLAsset(url: out)
        let da = (try? await a.load(.duration).seconds) ?? 0, db = (try? await b.load(.duration).seconds) ?? 0
        check("232.fadeShorter", abs((da - db) - SoftLoop.fade) < 0.15)
        let sa = try? await a.loadTracks(withMediaType: .video).first?.load(.naturalSize)
        let sb = try? await b.loadTracks(withMediaType: .video).first?.load(.naturalSize)
        check("232.sameSize", sa != nil && sa == sb)
        // The seam: the copy's last frame against its first, and against a frame 2 s before the end.
        let gen = AVAssetImageGenerator(asset: b); gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
        func frame(_ t: Double) async -> [UInt8]? {
            guard let (img, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)) else { return nil }
            let w = 64, h = 36
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let d = ctx.data else { return nil }
            return Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
        }
        func diff(_ x: [UInt8]?, _ y: [UInt8]?) -> Double {
            guard let x, let y, x.count == y.count else { return 999 }
            return Double(zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(x.count)
        }
        let first = await frame(0), last = await frame(db - 0.06), earlier = await frame(db - SoftLoop.fade - 0.06)
        check("232.seamless", diff(last, first) < diff(earlier, first) && diff(last, first) < 6)
        try? FileManager.default.removeItem(at: out)
    }

    // The playheads' times, and nothing shown when nothing timed is on the outputs.
    private static func playheads(_ check: (String, Bool) -> Void) {
        check("233.clock", PlayheadStrip.clock(0) == "0:00" && PlayheadStrip.clock(65.9) == "1:05" && PlayheadStrip.clock(3725) == "1:02:05")
        Live.shared.perform(.clearAll, source: "test")
        check("233.nothingTimed", PlayheadStrip.heads(live: Live.shared, deck: AudioDeck.shared, store: Store.shared).filter { $0.id != "music" }.isEmpty)
    }

    // A still screen isn't rendered or sent again for a sink that only needs a still now and then; others get every
    // frame. CueLights isn't shared to when it isn't open.
    private final class CountingSink: FrameSink, @unchecked Sendable {
        let every: Double?; private let lock = NSLock(); private var n = 0
        init(every: Double?) { self.every = every }
        var repeatStillEvery: Double? { every }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
        func deliver(_ buffer: CVPixelBuffer) { lock.lock(); n += 1; lock.unlock() }
    }
    @MainActor private static func stillFrames(_ check: (String, Bool) -> Void) async {
        Live.shared.perform(.clearAll, source: "test")
        check("236.pictures", FrameCompositor.isStill(.still(CIImage.empty())) && FrameCompositor.isStill(.overlay(CIImage.empty(), videos: []))
              && !FrameCompositor.isStill(.camera) && !FrameCompositor.isStill(.ndi))
        let id = UUID()
        let a = FrameCompositor(screenID: id, width: 320, height: 180, frameRate: 30, keying: false)
        let b = FrameCompositor(screenID: id, width: 320, height: 180, frameRate: 30, keying: false)
        let still = CountingSink(every: 1), every = CountingSink(every: nil)
        a.add(still); b.add(every); a.start(); b.start()
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        a.stop()
        check("236.stillSkipped", still.count >= 1 && still.count <= 4)
        // A busy Mac draws below 30 fps, so this gives it time: a sink wrongly sent stills once a second gets 9 at most.
        for _ in 0..<60 where every.count < 30 { try? await Task.sleep(nanoseconds: 100_000_000) }
        b.stop()
        if every.count < 30 { print("236.everyFrame: \(every.count) frames") }
        check("236.everyFrame", every.count >= 30)
        check("236.noCueLightsNoShare", LightsShareOutputs.cueLightsRunning || LightsShareOutputs.shared.running.isEmpty)
    }

    // Renaming a presentation by its name (double-click in the library or the slide grid's title).
    /// Who set up a slide's cues and a macro's steps, the Changes list, and taking back one older change.
    private static func editModeChanges(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let p = Presentation(name: "Edit Mode Test", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("one"), .text("two")])])
        Store.withTestActing { store.update(p) }
        let sid = p.groups[0].slides[0].id
        // Claude adds a cue through the connector.
        let before = store.snapshot()
        Store.connectorActing = true
        store.editSlide(sid, in: p.id) { $0.actions = [.clearAll] }
        Store.connectorActing = false
        store.registerConnectorUndo(before, name: "Claude: a cue on Edit Mode Test")
        let cue = store.presentation(p.id)?.groups[0].slides[0]
        check("239.aiStamped", cue?.cuesBy == "ai" && cue?.actions == [.clearAll])
        let aiEntry = store.changes.last
        check("239.aiLogged", aiEntry?.who == .ai && aiEntry?.name == "Claude: a cue on Edit Mode Test")
        // Then someone at the Mac adds a macro.
        let m = Macro(name: "Edit Mode Test Macro", actions: [.stopAudio])
        Store.withTestActing { store.editShow { $0.macros.append(m) } }
        check("239.youStamped", store.show.macros.first { $0.id == m.id }?.stepsBy == "you")
        check("239.youLogged", store.changes.last?.who == .you && store.changes.last?.name == "Added the Edit Mode Test Macro macro")
        // Taking back Claude's older change leaves the newer macro alone.
        if let e = aiEntry {
            check("239.noLaterOverlap", store.laterChanges(over: e).isEmpty)
            store.revert(e)
            check("239.revertedOne", store.presentation(p.id)?.groups[0].slides[0].actions.isEmpty == true)
            check("239.keptLater", store.show.macros.contains { $0.id == m.id })
            check("239.markedUndone", store.changes.first { $0.id == e.id }?.undone == true && store.changes.last?.name.hasPrefix("Took back") == true)
        }
        if let look = store.show.looks.first {
            check("239.sentence", Action.setLook(look.id).sentence == "Every screen to the \(look.name) look" && Action.setLook(look.id).stepTag == "Look")
        }
        store.editShow { $0.macros.removeAll { $0.id == m.id } }
        store.delete(p.id)
    }

    private static func renameInPlace(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let p = Presentation(name: "Rename Me", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        store.update(p); store.saveNow()
        let dir = store.root.appendingPathComponent("Presentations")
        func has(_ f: String) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent(f).path) }
        check("231.renamed", RenamableName.rename(p.id, to: "  Renamed Song  ") && store.presentation(p.id)?.name == "Renamed Song")
        store.saveNow()
        check("231.fileFollows", has("Renamed Song.json") && !has("Rename Me.json"))
        check("231.emptyKeeps", !RenamableName.rename(p.id, to: "   ") && store.presentation(p.id)?.name == "Renamed Song")
        check("231.sameIsNoChange", !RenamableName.rename(p.id, to: "Renamed Song"))
    }

    /// Security: what Claude sets up never sends off this Mac without the operator's yes, and the
    /// network rules for other computers.
    private static func securityGuards(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        let macro: [String: Any] = ["name": "Guard Test", "actions": [["http": ["method": "POST", "url": "https://guard-test.invalid/x", "body": "hi"]]]]
        var asked = ""
        let no = await AssistantTools.run("set_object", ["kind": "macro", "object": macro]) { q in asked = q; return false }
        check("sec.outboundAsked", asked.contains("guard-test.invalid"))
        check("sec.outboundRefusedUndone", no.isError && !store.show.macros.contains { $0.name == "Guard Test" })
        let yes = await AssistantTools.run("set_object", ["kind": "macro", "object": macro]) { _ in true }
        check("sec.outboundAllowedKept", !yes.isError && store.show.macros.contains { $0.name == "Guard Test" })
        var askedAgain = false
        _ = await AssistantTools.run("set_object", ["kind": "macro", "id": "Guard Test", "object": ["name": "Guard Test"]]) { _ in askedAgain = true; return true }
        check("sec.knownDestinationNotAskedAgain", !askedAgain)
        _ = await AssistantTools.run("delete_object", ["kind": "macro", "id": "Guard Test"]) { _ in true }
        var streamAsked = false
        let stream = await AssistantTools.run("broadcast", ["action": "status", "server": "rtmp://guard-test.invalid/live"]) { _ in streamAsked = true; return false }
        check("sec.streamServerAsked", streamAsked && Broadcast.shared.customServer != "rtmp://guard-test.invalid/live" && !stream.isError)
        check("sec.streamAddressRules", Broadcast.isStreamAddress("rtmp://a.example/live") && !Broadcast.isStreamAddress("file:/tmp/x")
              && !Broadcast.isStreamAddress("rtmp://a.example/live|file:/tmp/x") && !Broadcast.isStreamAddress("rtmp://a.example/[f=flv]x"))
        var readAsked = false
        _ = await AssistantTools.run("read_document", ["path": "~/.ssh/notes.txt"]) { _ in readAsked = true; return false }
        check("sec.hiddenFileAsked", readAsked)
        check("sec.documentsFree", DocumentText.isUsualPlace("~/Documents/Sermon.docx") && !DocumentText.isUsualPlace("~/Library/Keychains/x.txt"))
        let keep = store.show.control
        store.editShow { $0.control.allowRemoteControl = false; $0.control.allowedHosts = [] }
        // The real call (a setting named control), with a harmless port change alongside, so the check proves the
        // call reached the control settings and only the network keys were held back.
        let aiTry = await AssistantTools.run("set_object", ["kind": "setting", "id": "control", "object": ["value": [
            "allowRemoteControl": true, "allowedHosts": ["1.2.3.4"], "tcpPort": 57999]]]) { _ in true }
        check("sec.aiControlCallApplied", !aiTry.isError && store.show.control.tcpPort == 57999)
        check("sec.aiCantOpenNetwork", !store.show.control.allowRemoteControl && store.show.control.allowedHosts.isEmpty)
        NetAccess.update(store.show.control)
        check("sec.loopbackAlways", NetAccess.allows(host: "127.0.0.1") && NetAccess.allows(host: "::1"))
        check("sec.remoteOffRefused", !NetAccess.allows(host: "192.168.1.20"))
        var on = store.show.control; on.allowRemoteControl = true; on.allowedHosts = ["192.168.1.20"]
        NetAccess.update(on)
        check("sec.allowListed", NetAccess.allows(host: "::ffff:192.168.1.20") && !NetAccess.allows(host: "192.168.1.21"))
        check("sec.networkNoWindow", !TextCommand.run("window Finder", source: "TCP") && !TextCommand.run("camera", source: "HTTP"))
        // UDP sync can't act on the screens; its sender's address can be faked.
        let beforeUDP = Live.shared.stageMessage
        let udpCommand = try! JSONSerialization.data(withJSONObject: ["type": "command", "text": "stage UDP test"])
        PlaybackSync.shared.receive(udpCommand, from: nil, overUDP: true)
        check("sec.udpNoCommand", Live.shared.stageMessage == beforeUDP)
        PlaybackSync.shared.receive(udpCommand, from: nil)          // the same message from this app itself does act
        check("sec.syncCommandStillWorks", Live.shared.stageMessage == "UDP test")
        Live.shared.perform(.hideStageMessage, source: "Test")
        check("sec.udpConnectionOnly", PlaybackSync.connectionOnly == ["cue", "command", "next"])
        // The web remote: five wrong passwords from one address lock that address out, and nobody else.
        PasswordGuard.reset()
        for _ in 0..<PasswordGuard.limit { PasswordGuard.failed("192.168.1.30") }
        check("sec.guessLockout", PasswordGuard.isLockedOut("::ffff:192.168.1.30") && !PasswordGuard.isLockedOut("192.168.1.31"))
        check("sec.guessLockoutEnds", !PasswordGuard.isLockedOut("192.168.1.30", now: Date().addingTimeInterval(PasswordGuard.lockout + 1)))
        PasswordGuard.reset()
        for _ in 0..<(PasswordGuard.limit - 1) { PasswordGuard.failed("192.168.1.32") }
        PasswordGuard.succeeded("192.168.1.32"); PasswordGuard.failed("192.168.1.32")
        check("sec.guessResetOnSuccess", !PasswordGuard.isLockedOut("192.168.1.32"))
        PasswordGuard.reset()
        check("sec.remoteNoLocalStorage", !RemotePage.html.contains("localStorage.setItem"))
        check("names.ndiPrefix", NDIOutputs.prefix == "Innovation Screens ")
        // Without the runtime, an NDI screen's error says why and where to get it; with it, there is no error.
        let ndiScreen = ScreenConfig(name: "NDI check", output: .ndi(name: "NDI check", alpha: true))
        NDIOutputs.shared.lastError = nil
        NDIOutputs.shared.sync(screens: [ndiScreen])
        check("ndi.missingSaysWhereToGetIt", NDIFeed.runtime == nil
              ? NDIOutputs.shared.lastError?.contains(NDIRuntime.download.absoluteString) == true && NDIOutputs.shared.running.isEmpty
              : NDIOutputs.shared.lastError == nil && NDIOutputs.shared.running[ndiScreen.id] != nil)
        NDIOutputs.shared.sync(screens: [])
        NDIOutputs.shared.lastError = nil
        // The name as typed, to take over from another app; a library saved before the switch keeps the prefix.
        var exact = ndiScreen; exact.ndiExactName = true
        check("ndi.exactName", NDIOutputs.sourceName(of: exact) == "NDI check")
        check("ndi.prefixedName", NDIOutputs.sourceName(of: ndiScreen) == "Innovation Screens NDI check")
        check("ndi.exactNameSaved", (try? JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(exact)))?.ndiExactName == true)
        // The rename: an older library folder stays in use, and only an old-named app moves.
        let names = FileManager.default.temporaryDirectory.appendingPathComponent("names-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: names, withIntermediateDirectories: true)
        check("names.newLibraryFolder", LibraryLocation.appFolder(in: names).lastPathComponent == "Innovation Screens")
        try? FileManager.default.createDirectory(at: names.appendingPathComponent(EarlierNames.screens), withIntermediateDirectories: true)
        check("names.keepsLibraryFolder", LibraryLocation.appFolder(in: names).lastPathComponent == EarlierNames.screens)
        let oldApp = names.appendingPathComponent(NewName.oldFile), newApp = names.appendingPathComponent(NewName.newFile)
        check("names.renamesOldApp", NewName.target(for: oldApp, arguments: [])?.lastPathComponent == NewName.newFile)
        check("names.leavesNewApp", NewName.target(for: newApp, arguments: []) == nil)
        check("names.noRetry", NewName.target(for: oldApp, arguments: [NewName.keepFlag]) == nil)
        try? FileManager.default.createDirectory(at: newApp, withIntermediateDirectories: true)
        // These are saved on Macs already, so a tidy-up of names must never change them.
        check("names.savedNamesKept", EarlierNames.screens == ["Church", "front Screens"].joined() && EarlierNames.bundleID == ["com.church", "front.cuescreens"].joined())
        check("names.updateSameID", ChurchUpdates.isThisApp(EarlierNames.bundleID, current: EarlierNames.bundleID))
        check("names.updateNewID", ChurchUpdates.isThisApp(EarlierNames.newBundleID, current: EarlierNames.bundleID))
        check("names.updateOtherApp", !ChurchUpdates.isThisApp("com.example.other", current: EarlierNames.bundleID) && !ChurchUpdates.isThisApp(nil, current: nil))
        check("names.neverOverwrites", NewName.target(for: oldApp, arguments: []) == nil)
        try? FileManager.default.removeItem(at: names)
        await releaseReviewGuards(check)
        store.editShow { $0.control = keep }
        NetAccess.update(store.show.control)
    }

    /// The pre-release review's findings: every way around a guard gets the same answer as the direct way.
    private static func releaseReviewGuards(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        store.editShow { $0.control.allowRemoteControl = false; $0.control.allowedHosts = [] }
        NetAccess.update(store.show.control)

        // Sync: a Bonjour service name proves nothing about who answers, so it is never trusted by name.
        let service = NWConnection(to: .service(name: "Guard Test", type: "_cfplayback._tcp", domain: "local.", interface: nil), using: .tcp)
        check("sec.serviceNameNotTrusted", !NetAccess.allows(service))
        // This Mac's own network address counts as this Mac (Bonjour resolves an app here to it); others don't.
        let mine = NetAccess.localAddresses().first { !NetAccess.isLoopback($0) && !$0.hasPrefix("fe80") }
        check("sec.thisMacAddressLocal", mine.map { NetAccess.isThisMac($0) && NetAccess.allows(host: $0) } ?? true)
        check("sec.otherAddressRefused", !NetAccess.isThisMac("203.0.113.5") && !NetAccess.allows(host: "203.0.113.5"))

        // Network commands: a window or camera is refused however the command is worded.
        let win = WindowFeed.ref(bundleID: "", app: "guard-test-app", title: "")
        store.editShow { $0.media.append(win) }
        let wrapped = "go to media \(win.id.uuidString)"
        let parsed = CommandParser.parse(wrapped)
        check("sec.wrapperParsesToWindow", parsed.contains(where: TextCommand.capturesThisMac))
        check("sec.wrapperRefusedFromNetwork", !TextCommand.run(wrapped, source: "TCP") && !TextCommand.run("media\t\(win.id.uuidString)", source: "OSC"))
        check("sec.otherCommandsStillWork", !CommandParser.parse("go to slide 1").contains(where: TextCommand.capturesThisMac))
        store.editShow { $0.media.removeAll { $0.id == win.id } }

        // Files: importing (or attaching a chart) from a hidden folder asks first, like reading does.
        let hidden = FileManager.default.temporaryDirectory.appendingPathComponent(".guard-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        let note = hidden.appendingPathComponent("Guard Test Notes.txt")
        try? "Line one of a harmless test file".write(to: note, atomically: true, encoding: .utf8)
        let count = store.presentations.count
        var importAsked = false
        let imp = await AssistantTools.run("import_library", ["path": note.path]) { _ in importAsked = true; return false }
        check("sec.importAsksOutsideUsualPlaces", importAsked && imp.isError && store.presentations.count == count)
        var chartAsked = false
        _ = await AssistantTools.run("attach_chord_chart", ["presentation": "anything", "path": note.path]) { _ in chartAsked = true; return false }
        check("sec.chartAsksOutsideUsualPlaces", chartAsked)
        try? FileManager.default.removeItem(at: hidden)

        // Outbound: RossTalk is a destination like the rest, and a refused one leaves nothing behind.
        check("sec.rossTalkIsDestination", Action.sendRossTalk(host: "10.0.0.9", port: 7788, command: "GPI 1").destination == "RossTalk 10.0.0.9:7788")
        let ross: [String: Any] = ["name": "Ross Guard Test", "actions": [["sendRossTalk": ["host": "guard-test.invalid", "port": 7788, "command": "GPI 1"]]]]
        var rossAsked = ""
        let rossNo = await AssistantTools.run("set_object", ["kind": "macro", "object": ross]) { q in rossAsked = q; return false }
        check("sec.rossTalkAsked", rossAsked.contains("RossTalk guard-test.invalid:7788"))
        check("sec.rossTalkRefusedUndone", rossNo.isError && !store.show.macros.contains { $0.name == "Ross Guard Test" })

        // The Director address is the operator's to set, or Claude's with a yes.
        let dir = store.show.control.directorAddress
        _ = await AssistantTools.run("set_object", ["kind": "setting", "id": "control", "object": ["value": ["directorAddress": "198.51.100.7"]]]) { _ in true }
        check("sec.directorAddressOperatorOnly", store.show.control.directorAddress == dir)
        var dirAsked = false
        let dirNo = await AssistantTools.run("playback", ["action": "follow", "on": true, "director_address": "198.51.100.7"]) { _ in dirAsked = true; return false }
        check("sec.directorAddressAsked", dirAsked && dirNo.isError && store.show.control.directorAddress == dir)

        // Release tidy-up: no company folder baked in.
        check("names.noCompanyChartFolder", !(ChordCharts.defaultFolder?.path.contains("Dropbox-") ?? false))
    }

    private static func vocalFollower(_ check: (String, Bool) -> Void) {
        let n = VocalFollower.normalise
        let song: [[String]] = [[],                                                          // 0 intro
            n("Spirit is my calm reflection\nThe Lamp on which I stand"),                    // 1 (10 words)
            n("When everything around me is moving\nI've never been more sure"),            // 2 (11 words)
            n("She can't She can't"),                                                           // 3 (4 words), then a blank
            [],                                                                               // 4 interlude
            n("Snow came and heat blew")]                                                     // 5
        func feed(_ f: inout VocalFollower, _ text: String, from t: Double = 0) -> [VocalFollower.Move] {
            n(text).enumerated().map { f.heard($0.element, at: t + Double($0.offset) * 0.4) }
        }
        // Out of the intro on the first sung words, then the flip at the second to last word, not before.
        var f = VocalFollower(slides: song, index: 0)
        let a = feed(&f, "spirit is")
        check("222.fromBlank", a.last == .go(1) && f.locked)
        let b = feed(&f, "my calm reflection the lamp on which", from: 1)
        check("222.notEarly", !b.contains { $0 != .none } && f.index == 1)
        check("222.flipSecondToLast", f.heard("i", at: 5) == .go(2))
        // Third to last as the setting.
        var g = VocalFollower(slides: song, index: 2, flipWords: 3)
        let c = feed(&g, "when everything around me is moving ive never been")
        check("222.flipThirdToLast", c.last == .go(3) && c.dropLast().allSatisfy { $0 == .none })
        // Before a blank: no flip on words; the blank after the singing stops (quiet 1.5 s), not while singing.
        var h = VocalFollower(slides: song, index: 3)
        let d = feed(&h, "she cant she cant", from: 10)
        check("222.holdBeforeBlank", d.allSatisfy { $0 == .none } && h.index == 3)
        check("222.holdWhileLoud", h.tick(now: 12.5, quiet: false) == .none)
        check("222.holdShortQuiet", h.tick(now: 12.2, quiet: true) == .none)
        check("222.blankAfterQuiet", h.tick(now: 13.0, quiet: true) == .go(4))
        var h2 = VocalFollower(slides: song, index: 3)
        _ = feed(&h2, "she cant she cant", from: 10)
        check("222.blankAfterLongHold", h2.tick(now: 17.5, quiet: false) == .go(4))
        // Out of the interlude on the next line's first words.
        let e = feed(&h, "snow came", from: 20)
        check("222.outOfInterlude", e.last == .go(5))
        // The singer is a slide ahead: re-lock forward; never back.
        var r = VocalFollower(slides: song, index: 1)
        _ = feed(&r, "spirit is my")
        let fwd = feed(&r, "when everything around", from: 2)
        check("222.relockForward", fwd.contains(.go(2)) && r.index == 2)
        let back = feed(&r, "spirit is my calm", from: 4)
        check("222.neverBack", back.allSatisfy { $0 == .none } && r.index == 2)
        // A recogniser's near miss still counts; a different word doesn't.
        check("222.nearMiss", VocalFollower.same("reflections", "reflection") && VocalFollower.same("everythin", "everything") && !VocalFollower.same("lamp", "ramp"))
        // Words missed in a line, then the next line heard half right ("we through inspiration").
        let ff: [[String]] = [n("That I put my hope in morning\nWhen it's always been my guide"),
                              n("We're grateful through inspiration\nSo why would we stop now"), n("We won't we won't")]
        var s = VocalFollower(slides: ff, index: 0)
        _ = feed(&s, "that i put my hope in morning")
        let skip = feed(&s, "my guide", from: 4)
        let on = feed(&s, "we through inspiration", from: 6)
        check("222.missedWordsStillFlip", skip.contains(.go(1)) || on.contains(.go(1)))
        check("222.relockLongWords", s.index >= 1)
        var s2 = VocalFollower(slides: ff, index: 0)
        _ = feed(&s2, "that i put my hope")
        check("222.distinctiveSkip", s2.heard("always", at: 3) == .none && s2.progress == 10)
        // Locked with the pace known, it flips by where the singer must be, without hearing the flip word.
        // Slide 1 has 11 words (flip at the 10th), sung at 0.6 s a word; at most two words guessed.
        var pr = VocalFollower(slides: song, index: 1); pr.pace = 0.6
        _ = n("spirit is my").enumerated().map { pr.heard($0.element, at: Double($0.offset) * 0.6) }
        check("228.capped", pr.tick(now: 2.0, quiet: false) == .none && pr.index == 1)
        _ = n("calm reflection the lamp on").enumerated().map { pr.heard($0.element, at: 1.8 + Double($0.offset) * 0.6) }
        check("228.predictedEarly", pr.tick(now: 4.5, quiet: false) == .none)
        check("228.predictedFlip", pr.tick(now: 5.4, quiet: false) == .go(2))
        check("228.newSlideWaits", pr.tick(now: 9.0, quiet: false) == .none && pr.index == 2)
        // A pause (nothing placed for longer than four words take): it waits for words.
        var pp = VocalFollower(slides: song, index: 1); pp.pace = 0.6
        _ = n("spirit is my calm reflection").enumerated().map { pp.heard($0.element, at: Double($0.offset) * 0.6) }
        check("228.pauseWaits", pp.tick(now: 2.4 + 3.2, quiet: true) == .none)
        // The last words are placed together. A guess sent again, or revised, doesn't move it twice; one
        // word that is in a slide further on doesn't jump there (slide 7 to 13 on "she").
        var g2 = VocalFollower(slides: song, index: 1)
        _ = g2.place(n("spirit is my"), at: 0)
        _ = g2.place(n("spirit is my"), at: 0.5)
        _ = g2.place(n("spirit is"), at: 0.6)
        check("229.revisionNoDouble", g2.progress == 3 && g2.index == 1)
        _ = g2.place(n("spirit is my calm"), at: 1.2)
        check("229.nextWord", g2.progress == 4)
        check("229.oneWordNoJump", g2.place(n("spirit is my calm she"), at: 1.8) == .none && g2.index == 1)
        // The refrain of Calm Reflection as a recogniser heard it (slides 11 to 17), placed as the app does, the
        // last eight words each time. Late settled words ("should she stop now") don't move it on; "can" is "can't";
        // a cut-off "f" is dropped; it never goes back and never races through the short slides.
        check("230.contraction", VocalFollower.same("can", "cant") && !VocalFollower.same("lamp", "ramp") && n("she can t f") == ["she", "can", "t"].filter { $0.count > 1 })
        let ffr: [[String]] = ["Since I placed my hope in Jesus\nShe's always been my guide", "She's thankful in every season\nSo why would She stop now",
            "She can't She can't\nShe can't stop", "She can't stop", "She can't She can't\nShe can't stop", "She can't stop",
            "Spirit is my calm reflection\nThe Lamp on which I stand"].map(n)
        func sing(_ f: inout VocalFollower, _ hist: inout [String], _ text: String, _ t: inout Double) -> [Int] {
            var moves: [Int] = []
            for w in n(text) {
                hist.append(w); t += 0.45
                if case .go(let j) = f.place(Array(hist.suffix(8)), at: t) { moves.append(j) }
                if case .go(let j) = f.tick(now: t, quiet: false) { moves.append(j) }
            }
            return moves
        }
        var rf = VocalFollower(slides: ffr, index: 1); rf.pace = 0.36
        var hist: [String] = [], tt = 0.0
        _ = sing(&rf, &hist, "shes thankful in every season so why would she", &tt)
        let late = sing(&rf, &hist, "should she stop now", &tt)
        check("230.lateWordsStay", late.count <= 1 && rf.index <= 2)
        let rest = sing(&rf, &hist, "she can she can she can f she can f she can she can she can stop she can stop spirit is my", &tt)
        check("230.inOrder", rest == rest.sorted() && Set(rest).count == rest.count && rf.index == 6)
        var cf = VocalFollower(slides: ffr, index: 1); cf.pace = 0.36
        var ch: [String] = [], ct = 0.0
        let clean = sing(&cf, &ch, "shes thankful in every season so why would she stop now she cant she cant she cant stop she cant stop she cant she cant she cant stop she cant stop spirit is my", &ct)
        check("230.cleanEverySlide", clean == [2, 3, 4, 5, 6])
        // The operator moves it: it follows from there.
        var o = VocalFollower(slides: song, index: 1)
        _ = feed(&o, "spirit is my")
        o.moved(to: 5)
        check("222.operatorWins", o.index == 5 && o.progress == 0)
    }


    /// The MIDI note map, the presentation API compatibility port and ProPresenter follow's parsing (
    /// Brought to the public app), with their safety: all off in a new library, the API port answers
    /// only its own paths and refuses web pages, and Claude can't switch the port on.
    private static func compatibility(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let fresh = ControlSettings()
        check("compat.offByDefault", !fresh.midiMap.enabled && !fresh.proPresenterAPIEnabled && !fresh.proPresenterFollow)
        if let d = "{}".data(using: .utf8), let c = try? JSONDecoder().decode(ControlSettings.self, from: d) {
            check("compat.offWhenMissing", !c.midiMap.enabled && !c.proPresenterAPIEnabled && !c.proPresenterFollow)
        } else { check("compat.offWhenMissing", false) }
        let keep = store.show.control
        let keepMacros = store.show.macros, keepCollections = store.show.macroCollections, keepPlaylists = store.show.playlists

        // MIDI map
        let song = Presentation(name: "Compat Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two"), .text("three")])])
        store.update(song)
        let pl = Playlist(name: "Compat Test", items: [PlaylistItem(kind: .header("Worship")), PlaylistItem(kind: .presentation(song.id))])
        let m1 = Macro(name: "Compat A", actions: [.stageMessage("A ran")])
        let m2 = Macro(name: "Compat B", actions: [.stageMessage("B ran")])
        store.editShow { s in
            s.playlists.append(pl); s.macros += [m1, m2]
            s.macroCollections = [ItemCollection(name: "Reversed", items: [m2.id, m1.id])]
            s.control.midiMap = MIDIMap()
        }
        func note(_ n: Int, _ v: Int, ch: Int = 2) -> Bool {
            MIDIMapRunner.handle(MIDIService.Message(kind: .noteOn, channel: ch, number: n, value: v), source: "test")
        }
        check("compat.midiOffIgnored", !note(100, 127))
        store.editShow { $0.control.midiMap.enabled = true }
        check("compat.midiWrongChannel", !note(100, 127, ch: 1))
        check("compat.midiNoteOffIgnored", !note(100, 0))
        _ = note(117, store.playlistNumber(pl.id) ?? 0); _ = note(118, 2); _ = note(119, 3)
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("compat.midiTriggersSlide", live.slide?.presentationID == song.id && live.slide?.index == 2)
        _ = note(101, 127)
        check("compat.midiClearSlide", live.slide == nil)
        _ = note(126, 1); _ = note(127, 1)
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("compat.midiMacroByCollection", live.stageMessage == "B ran")
        check("compat.midiMissingHandled", note(127, 50))
        store.editShow { $0.control.midiMap.channel = 5; $0.control.midiMap.notes["clearAll"] = 60 }
        check("compat.midiRemapped", note(60, 127, ch: 5) && !note(100, 127, ch: 5))

        // Presentation API port
        func req(_ path: String, method: String = "GET", headers: [String: String] = [:]) -> HTTPResponse {
            PresentationAPI.serve(HTTPRequest(method: method, path: path, query: [:], headers: headers, body: Data()))
        }
        check("compat.apiVersion", req("/version").status == 200)
        check("compat.apiNoRemoteAPI", req("/api/status").status == 404 && req("/remote").status == 404)
        check("compat.apiRefusesWebPages", req("/v1/trigger/next", headers: ["origin": "https://evil.example", "host": "127.0.0.1:50001"]).status == 403
              && req("/v1/trigger/next", headers: ["host": "evil.example"]).status == 403
              && req("/v1/trigger/next", headers: ["sec-fetch-site": "cross-site"]).status == 403)
        check("compat.apiTriggersSlide", req("/v1/presentation/\(song.id.uuidString)/1/trigger").status == 204 && live.slide?.index == 1)
        check("compat.apiStatusSlide", String(decoding: req("/v1/status/slide").body, as: UTF8.self).contains("two"))
        check("compat.apiGroup", req("/v1/presentation/Compat Test Song/group/verse/trigger").status == 204 && live.slide?.index == 0)
        check("compat.apiMacro", req("/v1/macro/Compat A/trigger").status == 204)
        live.perform(.clearAll, source: "test")
        store.editShow { $0.control.proPresenterAPIEnabled = false }
        _ = await AssistantTools.run("set_object", ["kind": "control", "object": ["proPresenterAPIEnabled": true, "proPresenterAPIPort": 1234]]) { _ in true }
        check("compat.aiCantOpenAPI", !store.show.control.proPresenterAPIEnabled && store.show.control.proPresenterAPIPort != 1234)

        // ProPresenter follow: reading the published API's answers
        let version = Data(#"{"name":"ProPresenter","host_description":"ProPresenter 21.4","api_version":"v1"}"#.utf8)
        check("compat.followReadsVersion", ProPresenterMirror.version(version)?.contains("ProPresenter") == true)
        check("compat.followNothingLive", ProPresenterMirror.live(Data(#"{"presentation_index":null}"#.utf8)) == nil)

        store.delete(song.id)
        store.editShow { s in s.control = keep; s.macros = keepMacros; s.macroCollections = keepCollections; s.playlists = keepPlaylists }
    }


    // The church website's plan becomes a playlist: library songs by CCLI number or title, a missing song built
    // from the website's words or ChordPro chart, each song in the week's key. Made-up words only.
    private static func churchPlan(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let keepPlaylists = store.show.playlists
        check("church.siteHttps", ChurchPlatform.normalizedSite("church.example/team") == "https://church.example")
        check("church.siteRefusesHttp", ChurchPlatform.normalizedSite("http://church.example") == nil)

        var owned = Presentation(name: "Church Test Owned", kind: .song,
                                 groups: [SlideGroup(name: "Verse 1", color: .white, slides: [slide("Lanterns on the hill\nWe walk on")])])
        owned.ccli.songNumber = "7654321"
        store.update(owned)
        let plan: [String: Any] = [
            "id": "p1", "name": "Church Test Service", "startsAt": "2026-12-20T14:00:00.000+00:00",
            "items": [
                ["kind": "song", "title": "Renamed On The Website",
                 "song": ["title": "Renamed On The Website", "ccliNumber": "7654321", "key": "A", "chartKey": "G",
                          "chordChart": "Verse 1\n[G]Lanterns on the [C]hill\n[D]We walk on"]],
                ["kind": "song", "title": "Church Test New",
                 "song": ["title": "Church Test New", "ccliNumber": "", "key": "D", "chartKey": "C",
                          "chordChart": "{start_of_verse}\n[C]Rivers made of [F]glass\n[G]Shining as we pass\n{end_of_verse}"]],
                ["kind": "header", "title": "Church Test Heading"],
                ["kind": "song", "title": "Church Test Words",
                 "song": ["title": "Church Test Words", "ccliNumber": "", "key": "E",
                          "lyrics": "Verse 1\nPaper boats at dawn\nDrifting on\n\nOver the bay\n\n[Big Ending]\nHome by evening"]],
                ["kind": "song", "title": "Church Test Nowhere", "song": ["title": "Church Test Nowhere", "key": "G"]],
                ["kind": "sermon", "title": "Church Test Message"],
            ],
        ]
        let r = ChurchPlatform.apply(plan)
        let pl = store.show.playlists.first { $0.name == r.playlist }
        let ownedNow = store.presentations.first { $0.id == owned.id }
        let built = store.presentations.first { $0.name == "Church Test New" }
        check("church.playlistMade", pl?.items.count == 6)
        check("church.matchedByCCLI", ownedNow?.playKey == "A" && pl?.items.first.map { $0.kind == .presentation(owned.id) } == true)
        check("church.chordsAdded", ownedNow?.groups.contains { $0.slides.contains { $0.chords != nil } } == true)
        check("church.builtFromChart", built?.playKey == "D" && built?.key == "C" && built?.groups.isEmpty == false)
        // A heading stays a heading; a song or item with no slides anywhere is a spot to fill.
        check("church.headingIsHeader", pl?.items.contains { $0.kind == .header("Church Test Heading") } == true)
        check("church.noSlidesPlaceholder", pl?.items.contains { $0.kind == .placeholder("Church Test Nowhere") } == true
            && pl?.items.last.map { $0.kind == .placeholder("Church Test Message") } == true)
        check("church.saysWhatIsMissing", r.lines.contains { $0.hasPrefix("Church Test Nowhere: no slides yet") }
            && r.lines.contains { $0.hasSuffix("spots to fill: Church Test Message") })
        // With no chart at all, the website's words make the slides: a name starts a section, a blank line a slide.
        let worded = store.presentations.first { $0.name == "Church Test Words" }
        check("church.builtFromWords", worded?.groups.map(\.name) == ["Verse 1", "Big Ending"]
            && worded?.groups.first?.slides.map(\.plainText) == ["Paper boats at dawn\nDrifting on", "Over the bay"] && worded?.playKey == "E")
        // The words sent to the website make the same slides again, and only songs it has no words for are sent.
        let sent = worded.flatMap { ChurchPlatform.words(of: $0) }
        let again = LyricParser.parse(sent?["lyrics"] as? String ?? "")
        check("church.wordsRoundTrip", again.map(\.name) == worded?.groups.map(\.name)
            && again.flatMap { $0.slides.map(\.plainText) } == worded?.groups.flatMap { $0.slides.map(\.plainText) })
        let chorded = built.flatMap { ChurchPlatform.words(of: $0) }
        check("church.chordsSentWithKey", chorded?["chartKey"] as? String == "C" && (chorded?["chordChart"] as? String)?.contains("[C]Rivers") == true)
        let share = ChurchPlatform.songsToShare(plan).compactMap { $0["title"] as? String }
        check("church.sharesOnlyMissing", share == ["Renamed On The Website", "Church Test New"])
        // The version spelled the same wins over another with the same title.
        let other = Presentation(name: "Church Test Words (Live)", kind: .song,
                                 groups: [SlideGroup(name: "Verse 1", color: .white, slides: [slide("Other words")])])
        store.update(other)
        check("church.sameVersionFirst", ChurchPlatform.librarySong(title: "Church Test Words (Live)", ccli: "")?.song.id == other.id
            && ChurchPlatform.librarySong(title: "Church Test Words", ccli: "")?.song.id == worded?.id)
        store.delete(other.id)
        ChurchPlatform.apply(plan)
        check("church.replacesPlaylist", store.show.playlists.filter { $0.name == r.playlist }.count == 1)

        store.delete(owned.id)
        if let built { store.delete(built.id) }
        if let worded { store.delete(worded.id) }
        store.editShow { $0.playlists = keepPlaylists }
    }


    // The stream's layouts: scripture found by its reference, its own lower third chosen for it, the reference kept
    // on its own line, and a sermon picture boxed clear of the lower third and inside the frame.
    private static func streamLayout(_ check: (String, Bool) -> Void) {
        check("stream.referenceFound", StreamLayout.hasReference("For the earth is full of light\nJohn 3:16")
              && StreamLayout.hasReference("1 Corinthians 13:4-7 NIV\nLove waits a while")
              && !StreamLayout.hasReference("Point one\nWe walk together"))
        var scripture = LowerThird(name: "Scripture test")
        scripture.split = .lastLine
        check("stream.referenceLine", scripture.lines("A long verse\nthat wraps\nPsalm 23:1") == ("A long verse that wraps", "Psalm 23:1"))
        let words = LowerThird(name: "Words test")
        let store = Store.shared
        let keep = store.show.lowerThirds
        store.editShow { $0.lowerThirds += [words, scripture] }
        var look = ScreenLook(); look.lowerThirdID = words.id; look.scriptureLowerThirdID = scripture.id
        let point = PlaySlide(index: 0, groupIndex: 0, slideIndex: 0, group: SlideGroup(name: "Point 1", color: .white, slides: []), slide: .text("We walk together\nevery day"))
        let verse = PlaySlide(index: 1, groupIndex: 1, slideIndex: 0, group: SlideGroup(name: "Point 2", color: .white, slides: []), slide: .text("Light in the dark\nJohn 1:5"))
        let sermon = Presentation(name: "Stream test", kind: .message)
        check("stream.scriptureLowerThird", StreamLayout.lowerThird(look, presentation: sermon, slide: verse)?.id == scripture.id
              && StreamLayout.lowerThird(look, presentation: sermon, slide: point)?.id == words.id)
        store.editShow { $0.lowerThirds = keep }

        let box = PictureBox().frame(aspect: 16.0 / 9.0)
        let side = PictureBox(place: .left).frame(aspect: 4.0 / 3.0)
        let tall = PictureBox().frame(aspect: 0.6)
        check("stream.boxInFrame", [box, side, tall].allSatisfy { CGRect(origin: .zero, size: canvasSize).contains($0) })
        check("stream.boxAboveLowerThird", box.maxY <= canvasSize.height * 0.6 && tall.maxY <= canvasSize.height * 0.66 && box.minX > canvasSize.width / 2)
        check("stream.sideOnItsSide", side.minX < canvasSize.width / 2 && side.maxX <= canvasSize.width / 2 + 200)
    }


    // Sermon notes: red text and highlights in a Word document come back marked, in order. Made-up words only.
    // The church's updater: reads a release from GitHub's JSON, compares date-stamp builds, and never installs
    // while anything is live. Made-up release data only; nothing is downloaded.
    private static func churchUpdates(_ check: (String, Bool) -> Void) {
        check("updates.newer", ChurchUpdates.isNewer("20261220.090000", than: "20261219.201500"))
        check("updates.notOlder", !ChurchUpdates.isNewer("20261219.201500", than: "20261219.201500")
              && !ChurchUpdates.isNewer("20261101.000000", than: "20261219.201500"))
        check("updates.devBuildIsOld", ChurchUpdates.isNewer("20261219.201500", than: ""))
        check("updates.badBuild", !ChurchUpdates.isNewer("latest", than: "20261219.201500"))
        // The installer waits for the app only, with a limit, then stops the engine that outlives it, so it reopens.
        let installer = ChurchUpdates.installScript
        check("updates.reopens", installer.contains("kill -0 \"$app\"") && installer.contains("--screens-(engine|guard)")
              && installer.contains("/usr/bin/open \"$old\"") && !installer.contains("while pgrep -f \"$old/Contents/MacOS/\" >/dev/null; do sleep 0.5; done"))
        let json = #"{"tag_name":"build-20261220.090000","html_url":"https://github.com/example/screens/releases/tag/build-20261220.090000","assets":[{"name":"notes.txt","browser_download_url":"https://example.com/notes.txt"},{"name":"Innovation-Screens.zip","browser_download_url":"https://example.com/Innovation-Screens.zip"}]}"#
        let r = ChurchUpdates.release(from: Data(json.utf8))
        check("updates.release", r?.build == "20261220.090000" && r?.zip.lastPathComponent == "Innovation-Screens.zip")
        let other = #"{"tag_name":"v0.2.0","html_url":"https://example.com/r","assets":[{"name":"a.zip","browser_download_url":"https://example.com/a.zip"}]}"#
        check("updates.otherTagsIgnored", ChurchUpdates.release(from: Data(other.utf8)) == nil)
        let plain = #"{"tag_name":"build-20261220.090000","html_url":"https://example.com/r","assets":[{"name":"a.zip","browser_download_url":"http://example.com/a.zip"}]}"#
        check("updates.httpsOnly", ChurchUpdates.release(from: Data(plain.utf8)) == nil)
        let live = Live.shared
        let keep = live.message
        live.message = Live.LiveMessage(id: UUID(), text: "Made-up message")
        check("updates.liveBlocks", ChurchUpdates.somethingLive)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        let at = { (h: Int, m: Int) in cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: h, minute: m))! }
        check("updates.nightWindow", ChurchUpdates.isNightWindow(at(2, 0), calendar: cal) && ChurchUpdates.isNightWindow(at(3, 59), calendar: cal)
              && !ChurchUpdates.isNightWindow(at(4, 0), calendar: cal) && !ChurchUpdates.isNightWindow(at(1, 59), calendar: cal)
              && !ChurchUpdates.isNightWindow(at(11, 0), calendar: cal))
        live.message = keep
    }

    // Right-click on a screen: "Add a screen like this one" copies the screen and its settings in every look,
    // with its own output off; the scripture side panel starter sits at the left.
    private static func screenMenu(_ check: (String, Bool) -> Void) {
        check("screens.copyName", ScreenMenu.copyName("Side", taken: ["Side"]) == "Side 2"
              && ScreenMenu.copyName("Side 2", taken: ["Side", "Side 2", "Side 3"]) == "Side 4")
        let store = Store.shared
        let keep = store.show
        let first = ScreenConfig(name: "Made-up side", role: .audience)
        store.editShow { s in
            s.screens.append(first)
            if s.looks.isEmpty { s.looks.append(Look(name: "Made-up look")) }
            var sl = ScreenLook(); sl.layers = [.slide]
            s.looks[0].screens[first.id] = sl
        }
        let copyID = ScreenMenu.duplicate(first.id)
        let copy = store.show.screens.first { $0.id == copyID }
        let at = store.show.screens.firstIndex { $0.id == first.id }
        check("screens.duplicate", copy?.name == "Made-up side 2" && copy?.output == OutputTarget.none
              && at.map { store.show.screens.indices.contains($0 + 1) && store.show.screens[$0 + 1].id == copyID } == true)
        check("screens.duplicateLooks", copyID.flatMap { store.show.looks[0].screens[$0]?.layers } == [.slide])
        store.editShow { $0 = keep }
        // Section macros: a header's macro belongs to every item under it, up to the next header.
        var hdr = PlaylistItem(kind: .header("Made-up pre-service")); hdr.macroID = UUID()
        let pl = Playlist(name: "Made-up", items: [PlaylistItem(kind: .placeholder("Before")), hdr,
                                                   PlaylistItem(kind: .placeholder("Walk-in loop")),
                                                   PlaylistItem(kind: .header("Made-up worship")), PlaylistItem(kind: .placeholder("Song"))])
        check("sections.header", Live.sectionHeader(in: pl, at: 2)?.id == hdr.id && Live.sectionHeader(in: pl, at: 1)?.id == hdr.id
              && Live.sectionHeader(in: pl, at: 0) == nil && Live.sectionHeader(in: pl, at: 4)?.id != hdr.id)
        let round = (try? JSONEncoder().encode(hdr)).flatMap { try? JSONDecoder().decode(PlaylistItem.self, from: $0) }
        // A header saved before section macros has no macroID key at all.
        let oldData = (try? JSONEncoder().encode(PlaylistItem(kind: .header("Old")))) ?? Data()
        let old = try? JSONDecoder().decode(PlaylistItem.self, from: oldData)
        check("sections.saved", round?.macroID == hdr.macroID && !(String(data: oldData, encoding: .utf8) ?? "").contains("macroID")
              && old != nil && old?.macroID == nil)
        // Dragging a header takes its section along and never splits another; an empty header goes where it is dropped.
        func moved(_ from: Int, _ to: Int, in names: [String] = ["#A", "a1", "a2", "#B", "b1", "#C", "c1"]) -> String {
            var p = Playlist(name: "Made-up order", items: names.map { PlaylistItem(kind: $0.hasPrefix("#") ? .header($0) : .placeholder($0)) })
            p.moveItems(from: IndexSet(integer: from), to: to)
            return p.items.map { i -> String in
                switch i.kind { case .header(let n), .placeholder(let n): return n; default: return "?" }
            }.joined(separator: " ")
        }
        check("sections.moveUp", moved(5, 3) == "#A a1 a2 #C c1 #B b1" && moved(5, 0) == "#C c1 #A a1 a2 #B b1")
        check("sections.moveDown", moved(0, 5) == "#B b1 #A a1 a2 #C c1" && moved(0, 7) == "#B b1 #C c1 #A a1 a2")
        check("sections.moveNoSplit", moved(5, 1) == "#C c1 #A a1 a2 #B b1" && moved(0, 4) == "#B b1 #A a1 a2 #C c1")
        check("sections.moveOnItself", [0, 1, 2, 3].allSatisfy { moved(0, $0) == "#A a1 a2 #B b1 #C c1" })
        check("sections.moveLoose", moved(2, 1, in: ["x", "y", "#A", "a1"]) == "#A a1 x y")
        check("sections.moveEmpty", moved(3, 2, in: ["#A", "a1", "a2", "#New"]) == "#A a1 #New a2")
        check("sections.moveItem", moved(1, 5) == "#A a2 #B b1 a1 #C c1")
        // A placeholder's Add slides: every type starts with one group and an empty slide, named as asked.
        check("placeholder.blank", PresentationKind.allCases.allSatisfy { k in
            let b = NewItems.blank(k, name: "Made-up slot")
            return b.name == "Made-up slot" && b.kind == k && b.groups.count >= 1 && !(b.groups.first?.slides.isEmpty ?? true)
        })
        // Media picked for screens: only those screens show it (a stage screen too), and it survives a reload.
        let front = ScreenConfig(name: "Made-up front", role: .audience)
        var stage = ScreenConfig(name: "Made-up stage TV", role: .stage); stage.enabled = true
        let screens = [front, stage]
        var clip = MediaRef(path: "#102030", kind: .color)
        check("media.followsLook", clip.picked(for: front.id) == nil && MediaRouting.summary(clip, screens: screens) == "As the look decides")
        clip.screens = MediaRouting.toggle(clip, screen: stage.id, all: screens)        // the front screen was on; now both
        check("media.toggleToAll", clip.screens == .all)
        clip.screens = MediaRouting.toggle(clip, screen: front.id, all: screens)        // only the stage TV
        check("media.onlyStage", clip.picked(for: stage.id) == true && clip.picked(for: front.id) == false
              && MediaRouting.summary(clip, screens: screens) == "Made-up stage TV")
        let liveNow = Live.shared.media
        Live.shared.media = clip
        let look = ScreenLook()
        check("media.routing", MediaRouting.main(for: front, look: look) == nil && MediaRouting.onStage(stage)?.id == clip.id
              && MediaRouting.onStage(front) == nil)
        Live.shared.media = liveNow
        let saved = (try? JSONEncoder().encode(clip)).flatMap { try? JSONDecoder().decode(MediaRef.self, from: $0) }
        check("media.saved", saved?.screens == clip.screens)
        // A slide's actions: the right-click menu's adds and removes are plain edits of the list.
        var sl = Slide.text("Made-up words")
        let mac = Action.clearAll
        sl.actions.append(mac)
        check("slide.actionNamed", !mac.named.isEmpty && sl.actions == [.clearAll])
        // Custom media size: width and height apart, no ratio kept.
        var adj = MediaAdjust(); adj.scaling = .custom; adj.width = 200; adj.height = 100
        let square = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 50, height: 50))
        let placed = MediaFilter.apply(square, adj, into: CGSize(width: 1920, height: 1080), pointScale: 1).extent
        check("media.customSize", abs(placed.width - 200) < 1 && abs(placed.height - 100) < 1 && adj.changesPicture)
        // A video frame fills its whole frame even when the picture is smaller, so old frames can't show around it.
        let videoOut = MediaFilter.videoFrame(square, adj, into: CGSize(width: 1920, height: 1080), pointScale: 1).extent
        check("media.videoFrameCovers", abs(videoOut.width - 1920) < 1 && abs(videoOut.height - 1080) < 1 && videoOut.minX == 0 && videoOut.minY == 0)
        // The editor's outline matches how each fit draws: a 4:3 picture on a 16:9 frame.
        let four3 = CGSize(width: 400, height: 300), wide = CGSize(width: 1920, height: 1080)
        check("media.outlineSize", MediaEditorSheet.shownSize(.fit, natural: four3, frame: wide, custom: .zero) == CGSize(width: 1440, height: 1080)
              && MediaEditorSheet.shownSize(.fill, natural: four3, frame: wide, custom: .zero) == CGSize(width: 1920, height: 1440)
              && MediaEditorSheet.shownSize(.custom, natural: four3, frame: wide, custom: CGSize(width: 10, height: 20)) == CGSize(width: 10, height: 20))
        // Right-click, Edit opens the editor on that slide, not the one last edited.
        let editUI = UIState.shared
        let wasEditing = editUI.editing, wasPres = editUI.presentationID, wasSel = editUI.selectedSlideID, wasItem = editUI.itemIndex
        let editPres = UUID(), editSlide = UUID(), otherSlide = UUID()
        EditorMemory.slide[editPres] = otherSlide
        SlideGrid.openEditor(editPres, slide: editSlide, item: nil, ui: editUI)
        check("slide.editOpensThatSlide", editUI.editing && editUI.selectedSlideID == editSlide && EditorMemory.slide[editPres] == editSlide)
        EditorMemory.slide[editPres] = nil
        editUI.editing = wasEditing; editUI.presentationID = wasPres; editUI.selectedSlideID = wasSel; editUI.itemIndex = wasItem
        // Edit media's box: a corner keeps the shape and grows from the opposite corner, a side moves one edge,
        // and a picture that starts on the slide can't be pulled past it.
        let startBox = Box(x: 480, y: 270, w: 960, h: 540)
        let cornerBox = BoxHandle.bottomRight.resize(startBox, dx: 96, dy: 0, rules: MediaEditorSheet.sizeRules(.bottomRight, frame: wide)).box
        let sideBox = BoxHandle.left.resize(startBox, dx: -100, dy: 0, rules: MediaEditorSheet.sizeRules(.left, frame: wide)).box
        let pastBox = BoxHandle.bottomRight.resize(startBox, dx: 5000, dy: 5000, rules: MediaEditorSheet.sizeRules(.bottomRight, frame: wide)).box
        check("media.boxCorner", abs(cornerBox.x - 480) < 0.5 && abs(cornerBox.y - 270) < 0.5
              && abs(cornerBox.w / cornerBox.h - 960.0 / 540.0) < 0.01 && cornerBox.w > 960)
        check("media.boxSide", abs(sideBox.x - 380) < 0.5 && abs(sideBox.w - 1060) < 0.5 && abs(sideBox.h - 540) < 0.5)
        check("media.boxStaysOnSlide", pastBox.x + pastBox.w <= 1920.5 && pastBox.y + pastBox.h <= 1080.5
              && abs(pastBox.x - 480) < 0.5 && abs(pastBox.w / pastBox.h - 960.0 / 540.0) < 0.01)
        let adjBack = (try? JSONEncoder().encode(adj)).flatMap { try? JSONDecoder().decode(MediaAdjust.self, from: $0) }
        check("media.customSaved", adjBack?.scaling == .custom && adjBack?.width == 200 && adjBack?.height == 100)
        // The edit list names a slide by its picture when it has no words.
        var picSlide = Slide.text("")
        var picEl = SlideElement(); picEl.kind = .media; picEl.media = MediaRef(path: "/made-up/stage photo.png", kind: .image)
        picSlide.elements = [picEl]
        check("slide.rowTitle", EditorView.rowTitle(picSlide) == "Picture: stage photo.png" && EditorView.rowTitle(Slide.text("")) == "(empty)")
        // A picture dropped on the edit canvas becomes an object centred where it landed, kept on the canvas.
        var dropSlide = Slide.text("")
        let dropped = SlideCanvasEditor.place([SlideCommand(title: "a.png", media: MediaRef(path: "/made-up/a.png", kind: .image)),
                                               SlideCommand(title: "b.m4a", media: MediaRef(path: "/made-up/b.m4a", kind: .audio))],
                                              at: CGPoint(x: 1000, y: 600), in: &dropSlide)
        let dropEl = dropSlide.elements.first { $0.id == dropped.first }
        check("canvas.dropMedia", dropped.count == 1 && dropEl?.kind == .media && dropEl.map { abs($0.box.x + $0.box.w / 2 - 1000) < 1 && abs($0.box.y + $0.box.h / 2 - 600) < 1 } == true
              && dropSlide.audio?.path == "/made-up/b.m4a")
        let edge = SlideCanvasEditor.place([SlideCommand(title: "c.png", media: MediaRef(path: "/made-up/c.png", kind: .image))], at: CGPoint(x: 1915, y: 5), in: &dropSlide)
        let edgeEl = dropSlide.elements.first { $0.id == edge.first }
        check("canvas.dropStaysOn", edgeEl.map { $0.box.x >= 0 && $0.box.y >= 0 && $0.box.x + $0.box.w <= canvasSize.width + 0.5 } == true)
        // Clicking a playlist item runs its section's macro once; clicking the header runs it again.
        do {
            let keepShow = store.show, live = Live.shared
            let macro = Macro(name: "Made-up walk-in")
            var head = PlaylistItem(kind: .header("Made-up section")); head.macroID = macro.id
            let sectionPl = Playlist(name: "Made-up sections", items: [head, PlaylistItem(kind: .placeholder("One")), PlaylistItem(kind: .placeholder("Two"))])
            store.editShow { $0.macros.append(macro); $0.playlists.append(sectionPl) }
            func runs() -> Int { live.activity.filter { $0.contains("Section Made-up section: its macro ran") }.count }
            let before = runs()
            live.enterSection(playlist: sectionPl.id, item: 1)
            live.enterSection(playlist: sectionPl.id, item: 2)
            let once = runs() - before
            live.enterSection(playlist: sectionPl.id, item: 0, again: true)
            check("sections.onClick", once == 1 && runs() - before == 2)
            store.editShow { $0 = keepShow }
        }
        // A picture dropped on a slide in Show mode can be edited from the grid, or made movable in Edit mode.
        var bgSlide = Slide.text("")
        bgSlide.media = MediaRef(path: "/made-up/flyer.png", kind: .image)
        var sizedPic = bgSlide.media!; sizedPic.adjust = MediaAdjust(); sizedPic.adjust?.scaling = .custom; sizedPic.adjust?.width = 800; sizedPic.adjust?.height = 300
        SlideMediaEditor.set(sizedPic, in: &bgSlide, nil)
        check("slideMedia.editBackground", SlideMediaEditor.media(in: bgSlide, nil)?.adjust?.scaling == .custom && bgSlide.media?.adjust?.width == 800)
        let movedID = SlideCanvasEditor.detachBackground(&bgSlide)
        check("slideMedia.makeMovable", movedID != nil && bgSlide.media == nil && bgSlide.elements.first?.id == movedID
              && bgSlide.elements.first?.box == .full && bgSlide.elements.first?.media?.adjust?.width == 800)
        // A video slide's video ends on the next slide; a background or a media-bin video stays.
        let slideClip = MediaRef(path: "/made-up/walk-in.mov", kind: .video)
        check("slideVideo.endsOnNext", Live.endsOnNextSlide(slideClip, startedBy: slideClip.id)
              && !Live.endsOnNextSlide(slideClip, startedBy: nil) && !Live.endsOnNextSlide(slideClip, startedBy: UUID())
              && !Live.endsOnNextSlide(nil, startedBy: slideClip.id))
        // A look's stream settings survive a save and a relaunch (they were dropped on reading show.json).
        var streamLook = ScreenLook(); streamLook.scriptureLowerThirdID = UUID(); streamLook.pictureBox = PictureBox(place: .left)
        let lookBack = (try? JSONEncoder().encode(streamLook)).flatMap { try? JSONDecoder().decode(ScreenLook.self, from: $0) }
        check("looks.streamSaved", lookBack?.scriptureLowerThirdID == streamLook.scriptureLowerThirdID && lookBack?.pictureBox?.place == .left)
        let libFolder = URL(fileURLWithPath: "/made-up/Library")
        check("library.warnsWhenUnread", LibraryWarning.message(locked: true, movedAside: nil, folder: libFolder) != nil
              && LibraryWarning.message(locked: false, movedAside: libFolder.appendingPathComponent("show.unreadable-1.json"), folder: libFolder) != nil
              && LibraryWarning.message(locked: false, movedAside: nil, folder: libFolder) == nil)
        // The followed song is the one being played, never what is open in Edit mode.
        let songA = UUID(), songB = UUID(), songC = UUID()
        check("follow.cuedWins", FollowTarget.song(cued: songA, open: songB, editing: false, live: songC, selected: nil) == songA)
        check("follow.editingKeepsLive", FollowTarget.song(cued: nil, open: songB, editing: true, live: songA, selected: songC) == songA
              && FollowTarget.song(cued: nil, open: songB, editing: true, live: nil, selected: songC) == nil)
        check("follow.showModeCues", FollowTarget.song(cued: nil, open: songB, editing: false, live: songA, selected: nil) == songB)
        check("follow.noYankWhileEditing", !FollowTarget.mayOpenForOperator(open: songB, editing: true, live: songA, previous: songA)
              && !FollowTarget.mayOpenForOperator(open: songC, editing: false, live: songA, previous: songA)
              && FollowTarget.mayOpenForOperator(open: songA, editing: false, live: songA, previous: nil)
              && FollowTarget.mayOpenForOperator(open: nil, editing: false, live: nil, previous: nil))
        // The top bar's clear buttons each say what they clear when hovered, with their key.
        let clearHints = ClearBar.hints
        check("toolbar.clearHints", clearHints.count == 7 && clearHints.contains("Clear overlays (F4)")
              && clearHints.contains("Clear slide (F2)") && clearHints.contains("Clear video and pictures (F3)")
              && clearHints.contains("Stop audio") && clearHints.allSatisfy { !$0.isEmpty })
        // A picture or video dropped on the Overlays panel becomes a full-screen overlay; the panel names its screens.
        let crossOverlay = OverlayTools.overlay(for: MediaRef(path: "/made-up/Cross 4.mov", kind: .video, loop: false))
        check("overlays.fromMedia", crossOverlay?.name == "Cross 4" && crossOverlay?.elements.first?.box == .full
              && crossOverlay?.elements.first?.media?.loop == true && crossOverlay?.elements.first?.media?.muted == true
              && OverlayTools.overlay(for: MediaRef(path: "/made-up/a.m4a", kind: .audio)) == nil)
        let middle = ScreenConfig(name: "Made-up middle", role: .audience), sideScreen = ScreenConfig(name: "Made-up left", role: .audience)
        var middleLook = Look(name: "Made-up service")
        middleLook.screens[middle.id] = ScreenLook(layers: [.media, .props])
        middleLook.screens[sideScreen.id] = ScreenLook(layers: [.media, .slide])
        check("overlays.shownOn", OverlayTools.screens(showingOverlaysIn: middleLook, screens: [sideScreen, middle]) == ["Made-up middle"])
        // Overlays kept to the middle screen, in one look and then in all of them.
        var overlayShow = ShowConfig()
        overlayShow.screens = [sideScreen, middle]
        overlayShow.looks = [Look(name: "Made-up A"), Look(name: "Made-up B")]
        let lookA = overlayShow.looks[0].id
        OverlayTools.setShows(false, screen: sideScreen.id, look: lookA, in: &overlayShow)
        let shownIn = { (i: Int) in OverlayTools.screens(showingOverlaysIn: overlayShow.looks[i], screens: overlayShow.screens) }
        check("overlays.oneLook", shownIn(0) == ["Made-up middle"] && shownIn(1).count == 2
              && overlayShow.looks[0].look(for: sideScreen.id).layers.contains(.slide))
        OverlayTools.copyScreens(from: lookA, in: &overlayShow)
        check("overlays.everyLook", shownIn(1) == ["Made-up middle"])
        let set = ItemCollection(name: "Made-up set")
        overlayShow.propCollections = [set]
        let added = Prop(name: "Made-up overlay")
        OverlayTools.add([added], collection: set.id, to: &overlayShow)
        check("overlays.addedToCollection", overlayShow.props.contains { $0.id == added.id } && overlayShow.propCollections[0].items == [added.id])
        check("overlays.inShowMode", ShowGate.overlays.standard == .open)
        check("overlays.tabHidden", ShowMultiview.shownTab(.overlays, overlays: true) == .overlays
              && ShowMultiview.shownTab(.macros, overlays: true) == .macros && ShowMultiview.shownTab(.overlays, overlays: false) == .macros)
        let side = LowerThird.starters.first { $0.name == "Scripture, left side" }
        check("screens.scriptureLeft", side?.position == .left && (side?.height ?? 0) > 500 && (side?.width ?? 2000) < 960)
    }

    // A camera cue takes only its own screens, over whatever is live, and gives them back untouched.
    private static func cameraCues(_ check: (String, Bool) -> Void, pictures: URL) async {
        let store = Store.shared, live = Live.shared, cues = CameraCues.shared
        let before = store.show

        // Its screens, unless picked: the side screens in the room, never one that may feed the stream.
        let left = ScreenConfig(name: "Left Side", output: .display("Made-up A")), middle = ScreenConfig(name: "Middle", output: .display("Made-up B"))
        let copy = ScreenConfig(name: "Side for OBS", output: .ndi(name: "Side", alpha: true)), stream = ScreenConfig(name: "Stream", output: .display("Made-up C"))
        check("cue.autoSides", CameraCue.automaticScreens([left, middle, copy, stream]) == [left.id])
        check("cue.autoRoom", CameraCue.automaticScreens([middle, copy, stream]) == [middle.id])
        check("cue.streamFlagged", CameraCue.mayFeedStream(copy) && CameraCue.mayFeedStream(stream) && !CameraCue.mayFeedStream(left))

        // A library from before camera cues gets the Baptism Cue; one whose cues were all deleted stays empty.
        let old = try? JSONDecoder().decode(ShowConfig.self, from: Data("{}".utf8))
        let none = try? JSONDecoder().decode(ShowConfig.self, from: Data(#"{"cameraCues":[]}"#.utf8))
        check("cue.seeded", old?.cameraCues.map(\.name) == ["Baptism Cue"] && old?.cameraCues.first?.source == nil && none?.cameraCues.isEmpty == true)

        // Two made-up screens with their outputs off, a song with a background, and a cue on one of them.
        let side = ScreenConfig(name: "Made-up side"), main = ScreenConfig(name: "Made-up main")
        var cue = CameraCue.baptism
        cue.source = NDIFeed.ref(for: "MADE-UP-PHONE (Camera)")
        cue.screens = [side.id]
        store.editShow { $0.screens += [side, main]; $0.cameraCues = [cue] }
        let song = Presentation(name: "Cue Song", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("la la"), .text("lo lo")])])
        store.update(song)
        live.playMedia(MediaRef(path: "#204060", kind: .color))
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        let sideLook = store.liveLook(for: side.id), mainLook = store.liveLook(for: main.id), background = live.media
        func normal() -> Bool {
            store.liveLook(for: side.id) == sideLook && MediaRouting.main(for: side, look: sideLook)?.id == live.media?.id
        }
        check("cue.setup", normal())

        // Pressed with no picture yet: the screens stay as they are.
        check("cue.starts", cues.press(cue.id))
        check("cue.waitsForPicture", !cues.isOn && cues.activeID == cue.id && normal())
        cues.pictureArrivedForTest()
        let on = store.liveLook(for: side.id)
        check("cue.on", cues.isOn && MediaRouting.main(for: side, look: on)?.path == cue.source?.path)
        check("cue.words", on.layers.contains(.slide) && StreamLayout.lowerThird(on, presentation: song, slide: live.currentSlide) == cue.words
              && OverlaySnapshot.take(screenID: side.id).slide?.lowerThird == cue.words)
        check("cue.otherScreens", store.liveLook(for: main.id) == mainLook && MediaRouting.main(for: main, look: mainLook)?.id == background?.id)
        check("cue.liveUntouched", live.media?.id == background?.id && live.currentSlide?.slide.plainText == "la la")
        try? await Task.sleep(nanoseconds: 300_000_000)
        await picture(CueSwitches(), CGSize(width: 300, height: 110), pictures.appendingPathComponent("camera_cue_on.png"))

        // The song goes on, and a clear from the tracks leaves the camera up.
        live.perform(.next, source: "test")
        check("cue.followsSong", OverlaySnapshot.take(screenID: side.id).slide?.slide.plainText == "lo lo")
        live.perform(.clear(.media), source: "MIDI")
        check("cue.keptThroughAutomation", cues.isOn && live.media == nil)

        // Words off while it is on: the camera alone.
        store.editShow { $0.cameraCues[0].showWords = false }
        check("cue.noWords", OverlaySnapshot.take(screenID: side.id).slide == nil && MediaRouting.main(for: side, look: store.liveLook(for: side.id)) != nil)

        // Pressed again: back to normal, on the slide the song has reached.
        cues.press(cue.id)
        check("cue.off", !cues.isOn && cues.activeID == nil && normal() && live.currentSlide?.slide.plainText == "lo lo")

        // The operator's own Clear all takes the camera down too; deleting the cue does as well.
        cues.press(cue.id); cues.pictureArrivedForTest()
        live.perform(.clearAll)
        check("cue.clearAll", cues.activeID == nil)
        cues.press(cue.id); cues.pictureArrivedForTest()
        store.editShow { $0.cameraCues = [] }
        check("cue.deletedEnds", cues.activeID == nil)
        check("cue.needsSetup", !cues.start(cue.id))

        // The design survives being saved: no accent and no word build stay off.
        let read = (try? JSONEncoder().encode(cue)).flatMap { try? JSONDecoder().decode(CameraCue.self, from: $0) }
        check("cue.saved", read == cue)
        var plain = LowerThird(name: "Plain"); plain.accent = nil; plain.textBuild = nil
        check("lowerThird.saved", ([plain] + LowerThird.starters).allSatisfy { d in
            (try? JSONEncoder().encode(d)).flatMap { try? JSONDecoder().decode(LowerThird.self, from: $0) } == d
        })
        var box = PictureBox(); box.border = nil
        check("pictureBox.saved", (try? JSONEncoder().encode(box)).flatMap { try? JSONDecoder().decode(PictureBox.self, from: $0) } == box)

        store.editShow { $0.cameraCues = [cue] }
        // Off and ready, its row is the size of the Custom Tools Cues row; with no camera yet, a line says what to do.
        func height(_ v: some View) -> CGFloat { NSHostingView(rootView: v.frame(width: 300)).fittingSize.height }
        var empty = cue; empty.source = nil
        check("cue.rowLikeCues", height(CameraCueRow(cue: cue)) == height(CueStackBar()) && height(CameraCueRow(cue: empty)) > height(CueStackBar()))
        await picture(CueSwitches(), CGSize(width: 300, height: 72), pictures.appendingPathComponent("camera_cue_off.png"))
        await picture(CameraCueEditor(cueID: cue.id), CGSize(width: 1040, height: 760), pictures.appendingPathComponent("camera_cue_editor.png"))
        store.delete(song.id)
        store.editShow { $0 = before }
    }

    /// The full chord editor: what its edits do to a song, how it opens and closes, and a picture of it.
    private static func chordEditor(_ check: (String, Bool) -> Void, pictures: URL) async {
        // A line reads and writes back the same; a chord can sit past the last word, or on a line with no words.
        let line = "[G]Lanterns [D/F#]on the [Em7]hill [C]"
        let (words, placed) = ChordSheet.read(line)
        check("chords.lineRoundTrip", words == "Lanterns on the hill " && placed.map(\.at) == [0, 9, 16, 21] && ChordSheet.write(words, placed) == line)
        check("chords.pastTheEnd", ChordSheet.write("hill", [.init(at: 6, chord: "G")]) == "hill  [G]"
              && ChordSheet.write("", [.init(at: 0, chord: "G"), .init(at: 4, chord: "D")]) == "[G]    [D]"
              && ChordSheet.write("hill      ", [.init(at: 0, chord: "G")]) == "[G]hill")
        check("chords.tidy", ["em7", "d/f#", "[G]", "bb", "N.C.", "bridge", "x2", "cmaj7", " asus4 "].map(ChordSheet.tidy)
              == ["Em7", "D/F#", "G", "Bb", "N.C.", "bridge", "x2", "Cmaj7", "Asus4"])
        check("chords.stackWhenClose", ChordLineEditor.rows([.init(at: 0, chord: "Cmaj7"), .init(at: 1, chord: "G/B"), .init(at: 20, chord: "Am")], size: 20, charWidth: 12) == [0, 1, 0])

        // Placed in the playing key, saved in the chart's, and the other chords stay put.
        var one = Slide.text("Lanterns on the hill"); one.chords = "[D]Lanterns on the hill"
        var song = Presentation(name: "Made-up lantern song", groups: [SlideGroup(name: "Verse 1", color: .black, slides: [one])])
        song.playKey = "G"
        ChordSheet.set("[G]Lanterns on the [A]hill", on: one.id, in: &song)
        check("chords.savedInChartKey", song.key == "D" && song.groups[0].slides[0].chords == "[D]Lanterns on the [E]hill"
              && ChordSheet.shown(song.groups[0].slides[0], in: song) == "[G]Lanterns on the [A]hill")
        ChordSheet.call("A", &song)
        check("chords.keyRenamed", song.key == "A" && song.playKey == nil && song.groups[0].slides[0].chords == "[G]Lanterns on the [A]hill")
        ChordSheet.play(in: "B", &song)
        check("chords.keyMoved", ChordSheet.shown(song.groups[0].slides[0], in: song) == "[A]Lanterns on the [B]hill")
        ChordSheet.set("Lanterns on the hill", on: one.id, in: &song)
        check("chords.noneLeft", song.groups[0].slides[0].chords == nil)

        // New words keep the chords; another verse takes them word for word.
        check("chords.reword", ChordSheet.reword("[G]Lanterns on the [D]hill", to: "Lanterns up on the hill\nshine") == "[G]Lanterns up on the [D]hill\nshine")
        check("chords.carry", ChordSheet.carry("[G]Lanterns on the h[D]ill  [C]", onto: "Rivers of clear glass") == "[G]Rivers of clear g[D]lass  [C]")
        var changed = one; changed.elements[0].text = "Lanterns, on the hill"
        check("chords.punctuationSame", !ChordSheet.wordsChanged(changed))
        changed.elements[0].text = "Lanterns on the shore"
        check("chords.wordsChanged", ChordSheet.wordsChanged(changed))
        check("chords.inKey", ChordSheet.inKey("G").prefix(6) == ["G", "C", "D", "Em", "Am", "Bm"] && ChordSheet.inKey("Em").first == "Em")

        // Opening and closing it: from the slide editor it goes back there, from a menu it goes back to the slides.
        let store = Store.shared, ui = UIState.shared
        let was = (ui.editing, ui.presentationID, ui.selectedSlideID, ui.itemIndex, ui.mode)
        var two = Slide.text("Rivers made of glass\nrunning to the morning"); two.chords = "[G]Rivers made of [C]glass\nrunning [Em7]to the [D/F#]mo[D]rning"
        var full = Presentation(name: "Made-up lantern song", groups: [
            SlideGroup(name: "Verse 1", color: SlideGroup.defaultColor(for: "Verse"), slides: [one, two]),
            SlideGroup(name: "Verse 2", color: SlideGroup.defaultColor(for: "Verse"), slides: [.text("Windows full of evening\nwaiting for the light")]),
            SlideGroup(name: "Chorus", color: SlideGroup.defaultColor(for: "Chorus"), slides: [changed])])
        full.key = "G"
        store.update(full)
        ui.mode = .program
        ui.editing = false
        ui.openChords(full.id, slide: two.id)
        check("chords.opens", ui.editing && ui.editingChords && ui.presentationID == full.id && ui.selectedSlideID == two.id)
        await picture(ChordScreen(presentationID: full.id).foregroundStyle(Signal.ink).font(Signal.body).tint(Signal.accent),
                      CGSize(width: 1500, height: 900), pictures.appendingPathComponent("chord_editor_full.png"))
        ui.closeChords()
        check("chords.doneToSlides", !ui.editing && !ui.editingChords)
        ui.editing = true
        await picture(EditorView(presentationID: full.id).foregroundStyle(Signal.ink), CGSize(width: 1100, height: 900), pictures.appendingPathComponent("chord_editor_button.png"))
        ui.openChords(full.id)
        ui.closeChords()
        check("chords.doneToEditor", ui.editing && !ui.editingChords)
        ui.openChords(full.id)
        ui.editing = false
        check("chords.closesWithEditing", !ui.editingChords)
        // An editor that closes late must not take away the hooks of the one that replaced it.
        let hooks = EditorHooks.shared, first = UUID(), second = UUID()
        hooks.take(first); hooks.undo = {}
        hooks.take(second); hooks.undo = {}
        hooks.clear(first)
        let kept = hooks.undo != nil
        hooks.clear(second)
        check("chords.undoHooks", kept && hooks.undo == nil)

        ChordSheet.copy(from: full.groups[0].id, to: full.groups[1].id, in: &full)
        check("chords.copySection", full.groups[1].slides[0].chords == "[D]Windows full of evening\n[G]waiting for the [C]light")
        ui.presentationID = was.1; ui.selectedSlideID = was.2; ui.itemIndex = was.3; ui.mode = was.4; ui.editing = was.0
        store.delete(full.id)
    }

    /// The macro editor's fields sit below the Settings window's title bar. Measured in a window whose content
    /// runs under the title bar, as SwiftUI makes the Settings window.
    private static func settingsBelowTitleBar(_ check: (String, Bool) -> Void, pictures: URL) async {
        let store = Store.shared
        let macro = Macro(name: "Title Bar Test")
        store.editShow { $0.macros.append(macro) }
        let defaults = UserDefaults.standard
        let was = (defaults.string(forKey: "settingsPage"), UIState.shared.macroToEdit)
        EditMacroMenu.pick(macro.id)    // what right-clicking the macro in Show mode does
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 680),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: SettingsView().preferredColorScheme(.dark))
        w.setContentSize(NSSize(width: 1120, height: 680))
        w.orderFront(nil)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        func fields(_ v: NSView) -> [NSTextField] {
            ((v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + v.subviews.flatMap(fields)
        }
        let found = w.contentView.map(fields) ?? []
        let top = w.contentLayoutRect.maxY
        check("macros.editorFieldsFound", found.contains { $0.stringValue == macro.name } && found.count >= 2)
        check("macros.editorBelowTitleBar", top < w.frame.height && found.allSatisfy { $0.convert($0.bounds, to: nil).maxY <= top })
        if let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: pictures.appendingPathComponent("macro_editor.png"))
        }
        w.close()
        defaults.set(was.0, forKey: "settingsPage"); UIState.shared.macroToEdit = was.1
        store.editShow { $0.macros.removeAll { $0.id == macro.id } }
    }

    /// A playlist's slides scroll all the way down and back without being thrown back, and a slide show
    /// changing slides leaves the view where the operator scrolled it.
    private static func playlistScroll(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        func scrollView(_ v: NSView) -> NSScrollView? {
            if let s = v as? NSScrollView, s.documentView != nil { return s }
            for c in v.subviews { if let s = scrollView(c) { return s } }
            return nil
        }
        let was = (ui.playlistID, ui.presentationID, ui.itemIndex, ui.editing)
        var songs: [Presentation] = []
        for (n, count) in [6, 22, 3, 14, 30, 1, 9, 26].enumerated() {
            songs.append(Presentation(name: "Scroll Test \(n)", kind: .song, groups: (0..<count).map {
                SlideGroup(name: "Part \($0)", color: .white, slides: [slide("Song \(n) line \($0)")])
            }))
        }
        for p in songs { store.update(p) }
        let pl = Playlist(name: "Scroll Test", items: [PlaylistItem(kind: .header("Songs"))] + songs.map { PlaylistItem(kind: .presentation($0.id)) })
        store.editShow { $0.playlists.append(pl) }
        live.perform(.clearAll, source: "test")
        ui.playlistID = pl.id; ui.presentationID = songs[0].id; ui.itemIndex = 1; ui.playlistScroll = nil
        // The app's own window goes to the editor: showing this playlist too, it could take a jump meant for the
        // test's window, since the first view to answer clears the request.
        ui.editing = true

        let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 1000, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: PlaylistSlides(playlistID: pl.id).frame(width: 1000, height: 520).preferredColorScheme(.dark))
        w.orderFront(nil)
        await wait(1)
        if let sv = w.contentView.flatMap(scrollView) {
            func y() -> CGFloat { sv.contentView.bounds.minY }
            func room() -> CGFloat { (sv.documentView?.frame.height ?? 0) - sv.contentView.bounds.height }
            var heights: Set<Int> = []
            /// Wheel steps one way until the view stops; the number of steps that went the wrong way.
            func sweep(_ by: Int32, editing: Bool = false) async -> Int {
                var back = 0, still = 0
                for n in 0..<400 where still < 10 {
                    heights.insert(Int(room()))
                    if editing, n % 5 == 0 {      // a change to the show redraws every song
                        store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].name = "Scroll Test \(n)" } }
                    }
                    let a = y()
                    if let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0),
                       let e = NSEvent(cgEvent: c) { sv.scrollWheel(with: e) }
                    await wait(0.016)
                    let moved = by < 0 ? y() - a : a - y()
                    if moved < -1 { back += 1 }
                    still = abs(moved) < 1 ? still + 1 : 0
                }
                return back
            }
            let down = await sweep(-100)
            check("scroll.downToTheEnd", down == 0 && room() > 1000 && abs(y() - room()) < 2)
            let up = await sweep(100)
            check("scroll.backToTheTop", up == 0 && y() < 2)

            // A jump from the sidebar lands on the section, and scrolling works from there.
            ui.playlistScroll = pl.items[6].id
            await wait(0.9)
            func rowViews(_ v: NSView) -> [PlaylistRowAnchor.RowView] { ((v as? PlaylistRowAnchor.RowView).map { [$0] } ?? []) + v.subviews.flatMap(rowViews) }
            func rowFrame(_ i: Int) -> CGRect? {
                sv.documentView.flatMap { rowViews($0).first { $0.item == pl.items[i].id } }.flatMap(PlaylistRows.frame(of:))?.1
            }
            /// Whether an item is at the top of the view, or as near as the end of the list allows.
            func atTop(_ i: Int) -> Bool {
                guard let row = rowFrame(i) else { return false }
                return abs(min(row.minY, room()) - y()) < 2 && y() > 100
            }
            var landings = [Int(y())]
            check("scroll.jumpLands", atTop(6))
            let after = await sweep(-100)
            check("scroll.downAfterJump", after == 0 && abs(y() - room()) < 2)
            ui.playlistScroll = pl.items[4].id
            await wait(0.9)
            landings.append(Int(y()))
            check("scroll.jumpUpLands", atTop(4))
            let upAfter = await sweep(100, editing: true)
            check("scroll.upAfterJumpWhileEditing", upAfter == 0 && y() < 2)
            let downAgain = await sweep(-100, editing: true)
            check("scroll.downWhileEditing", downAgain == 0 && abs(y() - room()) < 2)
            check("scroll.heightHoldsStill", heights.count == 1)
            if ProcessInfo.processInfo.environment["CUESCREENS_SCROLLTEST"] != nil {
                print("SCROLL landed: \(landings) steps back: \([down, up, after, upAfter, downAgain]) heights: \(heights.sorted().prefix(12))")
            }
            if heights.count > 1 { print("playlistScroll heights: \(heights.sorted())") }

            // A slide show runs in the first song while the operator looks further down.
            var show = songs[0]; show.advanceEvery = 0.5; show.loops = true
            store.update(show)
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 1, slide: 0), source: "test")
            await wait(0.6)
            _ = await sweep(-100)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: sv)   // what a trackpad sends
            await wait(0.1)
            let at = y(), from = live.slide
            await wait(1.6)
            check("scroll.slideShowMoved", live.slide != from)
            check("scroll.slideShowLeavesTheView", at > 1000 && abs(y() - at) < 2)
            // Putting a slide up by hand follows it again.
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: 0), source: "test")
            await wait(0.8)
            check("scroll.clickFollowsAgain", y() < at - 500)
            // The track app changing slides: the view follows, until the operator scrolls away.
            let before = y()
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 5, slide: 0), source: "Playback")
            await wait(0.8)
            check("scroll.followsTheLyrics", y() > before + 200)
            _ = await sweep(-100)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: sv)
            await wait(0.1)
            let left = y()
            for n in 0..<3 {
                live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: n), source: "Playback")
                await wait(0.4)
            }
            check("scroll.lyricsLeaveTheView", live.slide?.itemIndex == 2 && live.slide?.index == 2 && left > 1000 && abs(y() - left) < 2)
            // The next song starting doesn't swap out the open one either. No wait while editing is off,
            // so the app's own window never shows the playlist.
            ui.editing = false
            ui.presentationID = songs[1].id; ui.itemIndex = 2
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 3, slide: 0), source: "Playback")
            check("scroll.lyricsLeaveTheSong", ui.presentationID == songs[1].id)
            ui.editing = true
            LiveFollow.backToLive()
            await wait(0.8)
            let row3 = rowFrame(3)
            check("scroll.backToLive", ui.presentationID == songs[2].id && !LiveFollow.away
                  && row3.map { $0.maxY > y() && $0.minY < y() + sv.contentView.bounds.height } == true)
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 1, slide: 0), source: "Playback")
            await wait(0.8)
            check("scroll.lyricsFollowedAgain", y() < left - 500 && (rowFrame(1).map { $0.maxY > y() } ?? false))
            // An item picked in the sidebar stays put too.
            ui.playlistScroll = pl.items[6].id
            await wait(0.9)
            let picked = y()
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 1, slide: 1), source: "Playback")
            await wait(0.8)
            check("scroll.lyricsLeaveThePick", atTop(6) && abs(y() - picked) < 2)
            // A slide far down a long song that isn't drawn yet.
            live.perform(.triggerPlaylistItem(playlist: pl.id, item: 5, slide: 29), source: "test")
            await wait(0.8)
            if let row = rowFrame(5) {
                if ProcessInfo.processInfo.environment["CUESCREENS_SCROLLTEST"] != nil {
                    print("SCROLL far slide: view \(Int(y())) row \(Int(row.minY)) to \(Int(row.maxY)) live \(live.slide?.itemIndex ?? -1):\(live.slide?.index ?? -1) handled \(LiveFollow.handled == live.slide) away \(LiveFollow.away)")
                }
                check("scroll.liveSlideInView", row.maxY - 40 > y() && row.maxY - 40 < y() + sv.contentView.bounds.height)
            } else { check("scroll.liveSlideInView", false) }
        } else { check("scroll.viewFound", false) }
        live.perform(.clearAll, source: "test")
        w.close()
        store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
        for p in songs { store.delete(p.id) }
        (ui.playlistID, ui.presentationID, ui.itemIndex, ui.editing) = was
    }

    /// A stage item's words sit where the editor puts them, plain or with chords, and change font.
    private static func stageText(_ check: (String, Bool) -> Void, pictures: URL) async {
        // Which part of the box the words are drawn in, as (across, down) from 0 to 2, or nil when nothing is drawn.
        func place(_ v: some View) async -> [Int]? {
            let size = CGSize(width: 900, height: 600)
            let host = NSHostingView(rootView: AnyView(v.frame(width: size.width, height: size.height).background(Color.black)))
            host.frame = NSRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 60_000_000)
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: rep)
            var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
            for y in stride(from: 0, to: rep.pixelsHigh, by: 4) {
                for x in stride(from: 0, to: rep.pixelsWide, by: 4) where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.5 {
                    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                }
            }
            guard x1 >= 0 else { return nil }
            return [(x0 + x1) * 3 / 2 / rep.pixelsWide, (y0 + y1) * 3 / 2 / rep.pixelsHigh]
        }

        let store = Store.shared, live = Live.shared
        let box = Box(x: 0, y: 0, w: 900, h: 600)
        var words = StageItem(kind: .currentText, box: box, size: 48)
        check("stageText.usualPlaces", TextSpot(of: words).title == "Top left" && TextSpot(of: StageItem(kind: .clock, box: box)).title == "Center")
        check("stageText.whichKinds", words.hasText && !StageItem(kind: .nextSlide, box: box).hasText && !StageItem(kind: .screen, box: box).hasText)

        var chorded = Slide.text("Rivers"); chorded.chords = "[G]Ri[C]vers"
        let song = Presentation(name: "Stage Text Song", kind: .song, groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("Lantern"), chorded])])
        store.update(song)
        for (n, name) in [(0, "plain"), (1, "chords")] {
            live.perform(.triggerSlide(presentation: song.id, index: n), source: "test")
            var wrong: [String] = []
            for (down, row) in TextSpot.rows.enumerated() {
                for (across, spot) in row.enumerated() {
                    spot.apply(to: &words)
                    if await place(StageItemView(item: words)) != [across, down] { wrong.append(spot.title) }
                }
            }
            if !wrong.isEmpty { print("stageText.\(name) out of place: \(wrong)") }
            check("stageText.\(name)", wrong.isEmpty)
        }

        // Saved with the layout; a font this Mac doesn't have stays in the list.
        words.font = "Made-up Sans"; words.weight = 800
        let back = (try? JSONEncoder().encode(words)).flatMap { try? JSONDecoder().decode(StageItem.self, from: $0) }
        check("stageText.saved", back == words && back?.shownFont == "Made-up Sans" && back?.shownWeight == 800)
        check("stageText.missingFontListed", StageTextChoices.fonts(including: "Made-up Sans").contains("Made-up Sans"))

        // The editor, with the words at the bottom right in another font.
        var layout = Defaults.stageLayout()
        if let i = layout.items.firstIndex(where: { $0.kind == .currentText }) {
            layout.items[i].font = "Georgia"; layout.items[i].vAlign = .bottom; layout.items[i].hAlign = .trailing
            await picture(StageLayoutEditor(layout: .constant(layout), selection: layout.items[i].id).foregroundStyle(Signal.ink).font(Signal.body).tint(Signal.accent).padding(18),
                          CGSize(width: 1240, height: 720), pictures.appendingPathComponent("stage_text_editor.png"))
        }
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
    }

    /// The stream (its look draws the words with a lower third theme) and the stage show the slide that is live, like
    /// the side screens, however quickly the slides come. Each slide is a longer row of letters, so its width says which it is.
    private static func streamWords(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let before = store.show
        live.perform(.clearAll, source: "test")
        let words = StageLayout(name: "Made-up stage", items: [StageItem(kind: .currentText, box: Box(x: 100, y: 100, w: 1720, h: 800), size: 90)])
        let side = ScreenConfig(name: "Made-up side"), stream = ScreenConfig(name: "Made-up stream")
        let stage = ScreenConfig(name: "Made-up stage", role: .stage, stageLayoutID: words.id)
        let screens = [side.id, stream.id, stage.id]
        var look = Look(name: "Made-up service")
        look.screens[side.id] = ScreenLook(layers: [.media, .slide, .announcements, .messages])
        look.screens[stream.id] = ScreenLook(layers: [.slide], themeID: Defaults.lowerThirdThemeID)
        store.editShow { $0.screens += [side, stream, stage]; $0.stageLayouts.append(words); $0.looks.append(look); $0.lookID = look.id }
        let count = 8
        let song = Presentation(name: "Stream Words Song", kind: .song, groups: [
            SlideGroup(name: "Verse 1", color: .white, slides: (1...count).map { .text(String(repeating: "M", count: $0)) })])
        store.update(song)
        // The same slide's words keep one identity, so a redraw is not a change.
        check("stream.wordsKeepIdentity", song.groups[0].slides[0].flattened == song.groups[0].slides[0].flattened)

        let size = CGSize(width: 480, height: 270)
        let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: size.width, height: size.height * 3), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: VStack(spacing: 0) {
            ForEach(screens, id: \.self) { ScreenComposite(screenID: $0).frame(width: size.width, height: size.height) }
        })
        w.orderFront(nil)

        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        func go(_ n: Int) { live.perform(.triggerSlide(presentation: song.id, index: n), source: "test") }
        // How wide the words are on each screen, top to bottom, as a part of the screen.
        func widths() -> [Double] {
            guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return [0, 0, 0] }
            v.cacheDisplay(in: v.bounds, to: rep)
            return screens.indices.map { n in
                var x0 = Int.max, x1 = -1
                for y in stride(from: rep.pixelsHigh * n / 3, to: rep.pixelsHigh * (n + 1) / 3, by: 3) {
                    for x in stride(from: 0, to: rep.pixelsWide, by: 2) where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.5 {
                        x0 = min(x0, x); x1 = max(x1, x)
                    }
                }
                return x1 < 0 ? 0 : Double(x1 - x0) / Double(rep.pixelsWide)
            }
        }
        // What each slide looks like once it has settled, taken slowly from cleared screens.
        var known: [[Double]] = []
        for n in 0..<count {
            live.perform(.clear(.slide), source: "test")
            await wait(0.7)
            go(n)
            await wait(0.8)
            known.append(widths())
        }
        let apart = screens.indices.allSatisfy { s in (1..<count).allSatisfy { known[$0][s] > known[$0 - 1][s] + 0.01 } }
        check("stream.slidesTellApart", apart)
        if !apart { print("stream: slide widths \(known)") }
        func shown() -> [Int] {
            let now = widths()
            return screens.indices.map { s in known.indices.min { abs(known[$0][s] - now[s]) < abs(known[$1][s] - now[s]) } ?? -1 }
        }

        // Each way of changing slides, as (seconds to wait after a slide, seconds the app is busy after it).
        let paces: [(name: String, steps: Int, gap: Double, busy: Double)] = [
            ("steady", 1, 0, 0), ("sameMoment", 2, 0, 0), ("nextTurn", 2, 0.001, 0), ("oneFrame", 3, 0.016, 0),
            ("duringTheFade", 4, 0.12, 0), ("atTheFadesEnd", 3, 0.44, 0), ("whileBusy", 3, 0.01, 0.15),
        ]
        var at = 0
        for pace in paces {
            var wrong: [String] = []
            for round in 0..<6 {
                for step in 0..<pace.steps {
                    // Forward, then back one, as when an operator corrects a slide.
                    at = (at + (round % 2 == 1 && step == pace.steps - 1 ? count - 1 : 1)) % count
                    go(at)
                    if pace.busy > 0 { Thread.sleep(forTimeInterval: pace.busy) }
                    if pace.gap > 0 { await wait(pace.gap) }
                }
                await wait(0.8)
                let s = shown()
                if s != [at, at, at] { wrong.append("live \(at), side \(s[0]), stream \(s[1]), stage \(s[2])") }
            }
            if !wrong.isEmpty { print("stream.\(pace.name): \(wrong)") }
            check("stream.\(pace.name)", wrong.isEmpty)
        }
        live.perform(.clear(.slide), source: "test")
        await wait(0.8)
        check("stream.clears", widths() == [0, 0, 0])

        w.close()
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
        store.editShow { $0 = before }
    }

    /// A projector that is off stays on offer, and Blackmagic output is part of the app.
    private static func displaysThatAreOff(_ check: (String, Bool) -> Void, pictures: URL) async {
        check("outputs.blackmagicBuiltIn", DeckLinkOutputs.shared.builtWithSDK)

        // Two of a model: macOS numbers them only while both are on.
        let one = SeenDisplay(id: "A", name: "Projector (1)"), two = SeenDisplay(id: "B", name: "Projector (2)")
        let both = SeenDisplay.merge([], connected: [one, two])
        let alone = SeenDisplay.merge(both, connected: [SeenDisplay(id: "B", name: "Projector")])
        check("outputs.offDisplayKept", alone.contains(one))
        check("outputs.numberKept", alone.contains(two) && alone.count == 2)
        check("outputs.renameFollows", SeenDisplay.merge(both, connected: [SeenDisplay(id: "B", name: "Wall")]).contains { $0.id == "B" && $0.name == "Wall" })
        let many = (0..<40).map { SeenDisplay(id: "old\($0)", name: "Old \($0)") }
        check("outputs.listStaysShort", SeenDisplay.merge(many, connected: [two]).count == 12 && SeenDisplay.merge(many, connected: [two]).last == two)
        check("outputs.sameDisplay", DisplayInfo.same("A|Projector (1)", "projector (1)") && DisplayInfo.same("A|x", "A|y")
              && !DisplayInfo.same("A|Projector", "B|Projector"))

        // A screen set to a display that is off keeps it, and one set by name takes the hardware id once it's there.
        let store = Store.shared, before = store.show, shown = Live.shared.showScreens
        guard let i = store.show.screens.firstIndex(where: { $0.role == .audience }) else { check("outputs.hasScreen", false); return }
        let id = store.show.screens[i].id
        func output() -> OutputTarget? { store.show.screens.first { $0.id == id }?.output }
        func put(_ o: OutputTarget) {
            store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { s.screens[i].output = o; s.screens[i].enabled = true } }
        }
        Live.shared.showScreens = true
        put(.display("Projector That Is Off (2)"))
        OutputWindows.shared.sync()
        check("outputs.offKeepsItsPlace", output() == .display("Projector That Is Off (2)") && DisplayCheck.missing.contains { $0.id == id })
        await picture(ScrollView { ScreenSetupView() }, CGSize(width: 980, height: 1500), pictures.appendingPathComponent("outputs-off.png"))
        if let d = DisplayInfo.all().first, DisplayInfo.all().filter({ $0.name == d.name }).count == 1 {
            put(.display(d.name))
            OutputWindows.shared.sync()
            check("outputs.namedDisplayPinned", output() == d.target)
        }
        store.show = before
        store.showChanged()
        Live.shared.showScreens = shown
        OutputWindows.shared.sync()
    }

    /// The box every editor sizes with: whatever is pulled, however far, the opposite side or corner stays exactly
    /// where it was, and a slow steady pull never makes the box jump.
    private static func adjustBox(_ check: (String, Bool) -> Void, pictures: URL) async {
        let boxes = [Box(x: 480, y: 270, w: 960, h: 540), Box(x: 120.5, y: 90.25, w: 333.3, h: 701.7)]
        let limit = CGRect(origin: .zero, size: canvasSize)
        let snapper = Snapper(others: [Box(x: 300, y: 200, w: 500, h: 400)])
        let rules: [BoxHandle.Rules] = [
            .init(), .init(keepShape: true), .init(minSize: CGSize(width: 100, height: 60), limit: limit),
            .init(limit: limit, snapper: snapper, within: 12), .init(keepShape: true, limit: limit, snapper: snapper, within: 12),
        ]
        let pulls: [(Double, Double)] = [(0.4, 0.4), (37, -21), (-250, 410), (5000, 5000), (-5000, -5000), (5000, -5000)]
        var moved: [String] = [], outside: [String] = [], shape: [String] = []
        for o in boxes { for hd in BoxHandle.allCases { for (n, r) in rules.enumerated() { for (dx, dy) in pulls {
            let b = hd.resize(o, dx: dx, dy: dy, rules: r).box
            let what = "\(hd) rules \(n) by \(dx), \(dy): \(b)"
            if !hd.movesLeft, abs(b.x - o.x) > 0.001 { moved.append(what) }
            if !hd.movesRight, abs(b.x + b.w - o.x - o.w) > 0.001 { moved.append(what) }
            if !hd.movesTop, abs(b.y - o.y) > 0.001 { moved.append(what) }
            if !hd.movesBottom, abs(b.y + b.h - o.y - o.h) > 0.001 { moved.append(what) }
            if b.w < 19 || b.h < 19 { outside.append(what) }
            if r.limit != nil, b.x < -0.5 || b.y < -0.5 || b.x + b.w > 1920.5 || b.y + b.h > 1080.5 { outside.append(what) }
            // Whole points on the moving sides bend the shape by less than one point.
            if r.keepShape, hd.isCorner, abs(b.w * o.h / o.w - b.h) > 2.5 { shape.append(what) }
        } } } }
        if !(moved + outside + shape).isEmpty { print("adjust: moved \(moved) outside \(outside) shape \(shape)") }
        check("adjust.oppositeSideStays", moved.isEmpty)
        check("adjust.staysInLimits", outside.isEmpty)
        check("adjust.keepsShape", shape.isEmpty)

        // A steady pull across a corner, half a point at a time, in directions where width and height disagree.
        var steady = true
        for keep in [false, true] { for hd in BoxHandle.allCases { for turn in stride(from: 0.0, to: 360, by: 30) {
            var last = boxes[0]
            for i in 1...300 {
                let d = Double(i) * 0.5, a = turn * .pi / 180
                let b = hd.resize(boxes[0], dx: d * cos(a), dy: d * sin(a), rules: .init(keepShape: keep)).box
                if abs(b.w - last.w) > 2.01 || abs(b.h - last.h) > 2.01 { steady = false }
                last = b
            }
        } } }
        check("adjust.noJumps", steady)

        // A turned box: the corner opposite stays put on the slide.
        func corner(_ hd: BoxHandle, _ b: Box, _ turn: Double) -> CGPoint {
            AdjustBox.place(hd, in: b, scale: CGSize(width: 1, height: 1), area: CGSize(width: 9000, height: 9000), rotation: turn)
        }
        let turned = Box(x: 900, y: 700, w: 600, h: 300)
        let after = BoxHandle.bottomRight.resize(turned, dx: 80, dy: 60, rules: .init(rotation: 30)).box
        let was = corner(.topLeft, turned, 30), now = corner(.topLeft, after, 30)
        check("adjust.turnedBox", after.w > turned.w && abs(was.x - now.x) < 0.01 && abs(was.y - now.y) < 0.01)

        // Every handle of a box as big as the canvas is inside the canvas, where it can be reached.
        let small = CGSize(width: 960, height: 540)
        check("adjust.handlesReachable", BoxHandle.allCases.allSatisfy { hd in
            let p = AdjustBox.place(hd, in: .full, scale: CGSize(width: 0.5, height: 0.5), area: small, rotation: 0)
            return p.x >= 5.5 && p.y >= 5.5 && p.x <= small.width - 5.5 && p.y <= small.height - 5.5
        })

        await adjustBoxByMouse(check)

        var theme = Theme(name: "Test"); theme.textBox = Box(x: 240, y: 160, w: 1300, h: 700)
        await picture(ThemeCanvas(theme: .constant(theme), sample: .song), small, pictures.appendingPathComponent("adjust_theme.png"))
        let slide = Slide(elements: [SlideElement(text: "Amazing grace", box: Box(x: 300, y: 250, w: 1100, h: 400))])
        await picture(SlideCanvasEditor(slide: .constant(slide), theme: theme, selection: .constant([slide.elements[0].id])), small,
                      pictures.appendingPathComponent("adjust_slide.png"))
    }

    /// Takes a press while its window is in the back: a build machine's window may never come to the front, and
    /// macOS then uses the first press only to bring it there.
    private final class PressableView: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// Drags the theme's right handle with mouse events sent to a real window. The still sides must not move, the
    /// pulled one must follow the pointer, and the theme must be saved once, at the end.
    private static func adjustBoxByMouse(_ check: (String, Bool) -> Void) async {
        final class Held { var theme = Theme(name: "Test"); var saves = 0 }
        let held = Held()
        let start = Box(x: 480, y: 270, w: 800, h: 540)
        held.theme.textBox = start
        let size = CGSize(width: 960, height: 540)
        let view = ThemeCanvas(theme: Binding(get: { held.theme }, set: { held.theme = $0; held.saves += 1 }), sample: .song)
            .frame(width: size.width, height: size.height)
        let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = PressableView(rootView: AnyView(view))
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        try? await Task.sleep(nanoseconds: 500_000_000)
        // The right handle, in window points from the bottom left; the canvas is drawn at half size.
        let from = NSPoint(x: (start.x + start.w) / 2, y: size.height - (start.y + start.h / 2) / 2)
        func send(_ type: NSEvent.EventType, _ dx: Double) async {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: from.x + dx, y: from.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
                w.sendEvent(e)
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        await send(.leftMouseDown, 0)
        for i in 1...20 { await send(.leftMouseDragged, Double(i) * 3) }
        let during = held.saves
        await send(.leftMouseUp, 60)
        try? await Task.sleep(nanoseconds: 200_000_000)
        let b = held.theme.textBox
        print("adjust.mouse: \(b), saves while dragging \(during), in all \(held.saves), app active \(NSApp.isActive), window key \(w.isKeyWindow), "
              + "under the pointer \(w.contentView?.hitTest(from).map { String(describing: type(of: $0)) } ?? "nothing")")
        check("adjust.mouseDrag", b.x == start.x && b.y == start.y && b.h == start.h && abs(b.w - start.w - 120) <= 2)
        check("adjust.savedOnce", during == 0 && held.saves == 1)
        w.close()
    }

    /// Saves a view as a picture beside the report, to look at.
    static func picture(_ v: some View, _ size: CGSize, _ file: URL) async {
        let host = NSHostingView(rootView: AnyView(v.frame(width: size.width, height: size.height).background(Signal.surface)))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 400_000_000)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    private static func markedNotes(_ check: (String, Bool) -> Void) {
        let xml = """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
        <w:p><w:r><w:t xml:space="preserve">Opening words for the room. </w:t></w:r><w:r><w:rPr><w:color w:val="FF0000"/></w:rPr><w:t>Lanterns on the hill</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:color w:val="000000"/></w:rPr><w:t>Plain black words</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:highlight w:val="yellow"/></w:rPr><w:t>Rivers made of glass</w:t></w:r></w:p>
        </w:body></w:document>
        """
        let runs = (try? MarkedText.docx(Data(xml.utf8))) ?? []
        let out = MarkedText.render(runs)
        check("marks.redFound", out.contains("⟦red⟧Lanterns on the hill⟦/red⟧"))
        check("marks.highlightFound", out.contains("⟦highlight yellow⟧Rivers made of glass⟦/highlight⟧"))
        check("marks.blackIsPlain", out.contains("\nPlain black words\n") && !out.contains("⟧Plain black words"))
        check("marks.listedInOrder", out.contains("1. [red] Lanterns on the hill") && out.contains("2. [highlight yellow] Rivers made of glass"))
        check("marks.colorNames", MarkedText.hexName("C00000") == "red" && MarkedText.hexName("0070C0") == "blue"
              && MarkedText.hexName("333333") == nil && MarkedText.hexName("auto") == nil)
    }

}
#endif
