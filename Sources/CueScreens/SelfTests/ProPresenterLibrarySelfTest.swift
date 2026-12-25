// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation

/// Writes the few protobuf shapes the import reads, so a made-up library can be built without ProPresenter.
private struct PBOut {
    var data = Data()
    private mutating func varint(_ v: UInt64) {
        var v = v
        while v >= 0x80 { data.append(UInt8(v & 0x7f) | 0x80); v >>= 7 }
        data.append(UInt8(v))
    }
    func int(_ n: Int, _ v: Int) -> PBOut { var o = self; o.varint(UInt64(n << 3)); o.varint(UInt64(v)); return o }
    func bytes(_ n: Int, _ d: Data) -> PBOut { var o = self; o.varint(UInt64(n << 3 | 2)); o.varint(UInt64(d.count)); o.data.append(d); return o }
    func double(_ n: Int, _ v: Double) -> PBOut {
        var o = self
        o.varint(UInt64(n << 3 | 1))
        withUnsafeBytes(of: v.bitPattern.littleEndian) { o.data.append(contentsOf: $0) }
        return o
    }
    func string(_ n: Int, _ s: String) -> PBOut { bytes(n, Data(s.utf8)) }
    func message(_ n: Int, _ m: PBOut) -> PBOut { bytes(n, m.data) }
}

extension BugfixSelfTest {
    /// A presentation of one group and one slide, with two arrangements and a background.
    private static func pro(_ words: String, media: String? = nil) -> Data {
        func ref(_ s: String) -> PBOut { PBOut().string(1, s) }
        let cue = UUID().uuidString, group = UUID().uuidString
        let text = PBOut().bytes(5, Data("{\\rtf1\\ansi \(words)}".utf8))
        let base = PBOut().message(1, PBOut().message(1, PBOut().message(13, text)))
        var c = PBOut().message(1, ref(cue))
            .message(10, PBOut().int(9, 11).message(23, PBOut().message(2, PBOut().message(1, base)))).int(12, 1)
        if let media {
            let url = PBOut().string(1, "file:///nowhere/\(media)").message(4, PBOut().string(2, "Media/Assets/\(media)"))
            c = c.message(10, PBOut().int(9, 2).message(20, PBOut().message(5, PBOut().message(2, url))))
        }
        func arrangement(_ name: String, _ times: Int) -> PBOut {
            (0..<times).reduce(PBOut().message(1, ref(UUID().uuidString)).string(2, name)) { o, _ in o.message(3, ref(group)) }
        }
        return PBOut().message(2, ref(UUID().uuidString)).string(3, "stale")
            .message(11, arrangement("Short", 1)).message(11, arrangement("Long", 2))
            .message(12, PBOut().message(1, PBOut().message(1, ref(group)).string(2, "Verse 1")).message(2, ref(cue)))
            .message(13, c).data
    }

    /// A whole made-up ProPresenter folder comes in: both libraries, media, playlists; twice adds nothing.
    static func proPresenterLibrary(_ check: (String, Bool) -> Void, pictures: URL) async {
        let store = Store.shared, fm = FileManager.default
        let keepOverlays = store.show.props
        let keepPlaylists = store.show.playlists, keepMedia = store.show.media
        let before = Set(store.presentations.map(\.id))
        let usb = fm.temporaryDirectory.appendingPathComponent("pp-\(UUID().uuidString)")
        let ws = usb.appendingPathComponent("ProPresenter")
        func put(_ path: String, _ d: Data) {
            let u = ws.appendingPathComponent(path)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: u)
        }
        put("Libraries/Main/PPL Lantern.pro", pro("Lanterns on the hill", media: "ppl-bg.png"))
        put("Libraries/Main/PPL Same.pro", pro("Same words"))
        put("Libraries/Main/PPL Lost.pro", pro("Lost picture", media: "ppl-gone.png"))
        put("Libraries/Main/PPL Broken.pro", Data([0xff, 0xff, 0xff]))
        put("Libraries/Youth/PPL Lantern.pro", pro("Lanterns, youth words"))
        put("Libraries/Youth/PPL Same.pro", pro("Same words"))
        put("Media/Assets/ppl-bg.png", Data([1, 2, 3]))
        put("Media/Assets/ppl-extra.mp4", Data([4, 5, 6]))
        put("Media/Thumbnails/ppl-small.png", Data([7]))
        func item(_ name: String, _ path: String) -> PBOut {
            PBOut().string(2, name).message(4, PBOut().message(1, PBOut()
                .string(1, "file:///Users/another/Documents/ProPresenter/" + path.replacingOccurrences(of: " ", with: "%20"))
                .message(4, PBOut().string(2, path))))
        }
        func list(_ name: String, _ items: [PBOut]) -> PBOut {
            PBOut().string(2, name).message(13, items.reduce(PBOut()) { $0.message(1, $1) })
        }
        let header = PBOut().string(2, "Worship").message(3, PBOut().string(9, ""))
        let first = list("PPL Sunday", [header, item("PPL Lantern", "Libraries/Main/PPL Lantern.pro"),
                                        item("PPL Lantern", "Libraries/Youth/PPL Lantern.pro"),
                                        PBOut().string(2, "Walk in loop").message(5, PBOut().string(1, "x"))])
        let folder = PBOut().string(2, "Last year").message(12, PBOut().message(1, list("PPL Sunday", [item("PPL Same", "Libraries/Youth/PPL Same.pro")])))
        put("Playlists/Library", PBOut().message(3, PBOut().message(12, PBOut().message(1, first).message(1, folder))).data)

        // Props: a looping video in front of a black box with a parked object, words on their own, and one with nothing in it.
        func object(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ parts: (PBOut) -> PBOut) -> PBOut {
            PBOut().message(1, parts(PBOut()
                .message(3, PBOut().message(1, PBOut().double(1, x).double(2, y)).message(2, PBOut().double(1, w).double(2, h)))
                .double(5, 1)))
        }
        func prop(_ name: String, _ base: PBOut) -> PBOut {
            PBOut().message(1, PBOut().string(1, UUID().uuidString)).string(2, name)
                .message(10, PBOut().int(9, 15).message(23, PBOut().message(3, PBOut().message(1, base)))).int(12, 1)
        }
        func film(_ file: String, loops: Bool) -> PBOut {
            let play = PBOut().double(2, 2).double(3, 30).double(11, 30)
            return PBOut().message(2, PBOut().string(1, "file:///nowhere/\(file)").message(4, PBOut().string(2, "Media/Assets/\(file)")))
                .message(6, PBOut().message(1, PBOut().message(5, PBOut().double(1, 1920).double(2, 1080)))
                    .message(3, loops ? play.int(12, 1) : play))
        }
        let black = PBOut().message(1, PBOut().double(4, 1)).int(4, 1)
        let moving = PBOut()
            .message(1, object(0, 0, 1920, 1080) { $0.message(9, PBOut().message(3, film("ppl-extra.mp4", loops: true)).int(4, 1)) })
            .message(1, object(0, 0, 1920, 1080) { $0.message(9, black) })
            .message(1, object(100, 1400, 300, 100) { $0.message(9, black) })
        let words = PBOut().message(1, object(100, 200, 800, 300) {
            $0.message(9, PBOut().message(1, PBOut().double(3, 1).double(4, 1)))
                .message(13, PBOut().bytes(5, Data("{\\rtf1\\ansi Text the church}".utf8)))
        })
        let gone = PBOut().message(1, object(0, 0, 1920, 1080) { $0.message(9, PBOut().message(3, film("ppl-nope.mp4", loops: false)).int(4, 1)) })
        let propsFile = PBOut().message(2, prop("PPL Motion", moving)).message(2, prop("PPL Words", words.int(4, 1)))
            .message(2, prop("PPL Empty", PBOut())).message(2, prop("PPL Lost Film", gone)).data
        put("Configuration/Props", propsFile)

        let source = ProPresenterLibrary.source(in: usb)
        check("ppl.foundOnDrive", source?.workspace.lastPathComponent == "ProPresenter")
        check("ppl.foundFromLibraries", ProPresenterLibrary.source(in: ws.appendingPathComponent("Libraries"))?.workspace.lastPathComponent == "ProPresenter")
        guard let source else { return }
        let r = await ProPresenterLibrary.run(source, mediaFolder: true)

        func named(_ n: String) -> Presentation? { store.presentations.first { $0.name == n } }
        let main = named("PPL Lantern"), youth = named("PPL Lantern (Youth)")
        check("ppl.bothVersions", main?.groups.first?.slides.first?.elements.first?.text == "Lanterns on the hill"
              && youth?.groups.first?.slides.first?.elements.first?.text == "Lanterns, youth words")
        check("ppl.repeatLeftOut", named("PPL Same") != nil && named("PPL Same (Youth)") == nil)
        check("ppl.count", store.presentations.filter { !before.contains($0.id) }.count == 4)
        let bg = main?.groups.first?.slides.first?.media?.path ?? ""
        check("ppl.mediaCopied", bg.hasPrefix(store.mediaDir.standardizedFileURL.path + "/") && fm.fileExists(atPath: bg))
        let bin = Set(store.show.media.map(\.name))
        check("ppl.mediaBin", bin.contains("ppl-bg.png") && bin.contains("ppl-extra.mp4") && !bin.contains("ppl-small.png"))
        check("ppl.problemsTold", r.check.contains { $0.hasPrefix("PPL Broken.pro") } && r.check.contains { $0.contains("ppl-gone.png") && $0.contains("PPL Lost") })

        let sunday = store.show.playlists.first { $0.name == "PPL Sunday" }
        check("ppl.playlistRightSongs", sunday?.items.map(\.kind) == [.header("Worship"), .presentation(main?.id ?? UUID()), .presentation(youth?.id ?? UUID())])
        check("ppl.playlistSameName", store.show.playlists.first { $0.name == "PPL Sunday 2" }?.items.count == 1)
        check("ppl.playlistOtherTold", r.check.contains { $0.contains("PPL Sunday") && $0.contains("1 other item") })

        // The arrangement the network API names, on the right playlist only.
        if let sunday, let main, let youth, let item = sunday.items.dropFirst().first, let other = sunday.items.last {
            let made = ProPresenterPlaylists.Made(id: sunday.id, name: "PPL Sunday", items: [("PPL Lantern", item.id, main.id), ("PPL Lantern", other.id, youth.id)])
            ProPresenterLibrary.setArrangements([("PPL Sunday", [("PPL Same", "Short")]),
                                                 ("PPL Sunday", [("PPL Lantern", "Long"), ("PPL Lantern", "")])], on: [made])
            let now = store.show.playlists.first { $0.id == sunday.id }
            check("ppl.arrangement", now?.items[1].arrangementID == main.arrangements.first { $0.name == "Long" }?.id
                  && now?.items[1].arrangementID != nil && now?.items[2].arrangementID == nil)
        } else { check("ppl.arrangement", false) }

        // Again: nothing doubles.
        let songs = store.presentations.count, lists = store.show.playlists.count, media = store.show.media.count
        let files = (try? fm.contentsOfDirectory(atPath: store.mediaDir.path))?.count
        _ = await ProPresenterLibrary.run(source, mediaFolder: true)
        check("ppl.againAddsNothing", store.presentations.count == songs && store.show.playlists.count == lists && store.show.media.count == media
              && (try? fm.contentsOfDirectory(atPath: store.mediaDir.path))?.count == files)
        check("ppl.originalsKept", fm.fileExists(atPath: ws.appendingPathComponent("Media/Assets/ppl-bg.png").path)
              && fm.fileExists(atPath: ws.appendingPathComponent("Libraries/Main/PPL Lantern.pro").path))

        // The props file: videos play, objects stack the right way round, what can't be shown is told.
        let motion = store.show.props.first { $0.name == "PPL Motion" }
        let film1 = motion?.elements.last?.media
        check("ppl.fileVideo", film1?.kind == .video && film1?.loop == true && film1?.muted == true && film1?.adjust?.inPoint == 2
              && film1?.adjust?.outPoint == nil && film1?.path.hasPrefix(store.mediaDir.standardizedFileURL.path + "/") == true)
        check("ppl.fileOrder", motion?.elements.map(\.kind) == [.shape, .media])
        let wordy = store.show.props.first { $0.name == "PPL Words" }
        check("ppl.fileWords", wordy?.elements.map(\.kind) == [.shape, .text] && wordy?.elements.last?.text == "Text the church"
              && wordy?.elements.last?.fill == nil && wordy?.elements.last?.box == Box(x: 100, y: 200, w: 800, h: 300))
        check("ppl.fileTold", r.check.contains { $0.contains("PPL Empty") } && r.check.contains { $0.contains("ppl-nope.mp4") }
              && !store.show.props.contains { $0.name == "PPL Lost Film" })
        // A still picture an earlier import made becomes the video, keeping its id; an edited one is left alone.
        let stillFile = store.mediaDir.appendingPathComponent("Prop PPL Motion.jpg")
        try? Data([9]).write(to: stillFile)
        if let motion, let i = store.show.props.firstIndex(where: { $0.id == motion.id }), let ref = MediaRef.from(url: stillFile),
           let still = OverlayTools.overlay(for: ref) {
            let entries = ProPresenterProps.load(workspace: ws, mediaDir: store.mediaDir) ?? []
            store.editShow { $0.props[i].elements = still.elements }
            let fixed = await ProPresenterLive.addProps(entries, picture: nil)
            check("ppl.stillReplaced", store.show.props[i].id == motion.id && store.show.props[i].elements.last?.media?.kind == .video
                  && fixed.lines.first?.contains("1 still picture replaced") == true)
            store.editShow { $0.props[i].elements = [SlideElement(text: "Mine")] }
            _ = await ProPresenterLive.addProps(entries, picture: nil)
            check("ppl.editedKept", store.show.props[i].elements.first?.text == "Mine")
        } else { check("ppl.stillReplaced", false) }
        try? fm.removeItem(at: stillFile)

        // Without the file, props become overlays by name: the media file of the same name when there is one, else ProPresenter's picture.
        let keepProps = store.show.props
        let theirs = [(id: "a", name: "ppl-extra"), (id: "b", name: "PPL Cross/Star"), (id: "c", name: "PPL Gone")]
        final class Asked { var ids: [String] = [] }
        let asked = Asked()
        let answer: @MainActor (String) async -> Data? = { id in asked.ids.append(id); return id == "b" ? Data([9, 9]) : nil }
        let props = await ProPresenterLive.addProps(theirs, picture: answer)
        let video = store.show.props.first { $0.name == "ppl-extra" }?.elements.first?.media
        let still = store.show.props.first { $0.name == "PPL Cross/Star" }?.elements.first?.media
        check("ppl.propVideo", video?.kind == .video && video?.name == "ppl-extra.mp4" && video?.loop == true)
        check("ppl.propPicture", still?.kind == .image && still.map { fm.fileExists(atPath: $0.path) } == true && asked.ids == ["b", "c"])
        check("ppl.propsTold", props.lines == ["Props: 2 added as overlays"] && props.check.contains { $0.contains("PPL Gone") })
        let again = await ProPresenterLive.addProps(Array(theirs.prefix(2)), picture: answer)
        check("ppl.propsOnce", again.lines == ["Props: 0 added as overlays, 2 already here"] && store.show.props.count == keepProps.count + 2)
        await picture(ShowMultiview(), CGSize(width: 360, height: 900), pictures.appendingPathComponent("show-overlays.png"))
        await picture(ShowMultiview(tab: .macros), CGSize(width: 360, height: 900), pictures.appendingPathComponent("show-macros.png"))
        store.editShow { $0.props = keepProps }
        if let still { try? fm.removeItem(atPath: still.path) }

        await picture(ImportSheet(), CGSize(width: 520, height: 700), pictures.appendingPathComponent("import-sheet.png"))

        for p in store.presentations where !before.contains(p.id) { store.delete(p.id) }
        store.editShow { $0.playlists = keepPlaylists; $0.media = keepMedia; $0.props = keepOverlays }
        try? fm.removeItem(at: usb)
    }

    /// A second import: what is new or changed in ProPresenter comes in, and what was changed here stays.
    static func proPresenterUpdates(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, fm = FileManager.default
        let keepShow = store.show, before = Set(store.presentations.map(\.id))
        let recordFile = ProPresenterUpdate.Record.file(in: store.root)
        let ws = fm.temporaryDirectory.appendingPathComponent("ppu-\(UUID().uuidString)")
        var day = Date(timeIntervalSince1970: 1_700_000_000)
        func put(_ path: String, _ d: Data) {
            let u = ws.appendingPathComponent(path)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: u)
            day += 60
            try? fm.setAttributes([.modificationDate: day], ofItemAtPath: u.path)
        }
        func ref(_ s: String) -> PBOut { PBOut().string(1, s) }
        func file(_ name: String) -> PBOut {
            PBOut().string(1, "file:///nowhere/\(name)").message(4, PBOut().string(2, "Media/Assets/\(name)"))
        }
        func full(_ parts: PBOut) -> PBOut {
            PBOut().message(1, parts.message(3, PBOut().message(1, PBOut().double(1, 0).double(2, 0)).message(2, PBOut().double(1, 1920).double(2, 1080))).double(5, 1))
        }
        /// One slide of words and one that is only a picture placed on it.
        let first = UUID().uuidString, second = UUID().uuidString, group = UUID().uuidString
        func deck(_ words: String, picture: String) -> Data {
            func cue(_ id: String, _ base: PBOut) -> PBOut {
                PBOut().message(1, ref(id)).message(10, PBOut().int(9, 11).message(23, PBOut().message(2, PBOut().message(1, base)))).int(12, 1)
            }
            let text = PBOut().message(1, full(PBOut().message(13, PBOut().bytes(5, Data("{\\rtf1\\ansi \(words)}".utf8)))))
            let fill = PBOut().message(3, PBOut().message(2, file(picture)).message(5, PBOut())).int(4, 1)
            let shown = PBOut().message(1, full(PBOut().message(9, fill)))
            return PBOut().message(2, ref(UUID().uuidString))
                .message(12, PBOut().message(1, PBOut().message(1, ref(group)).string(2, "Before service")).message(2, ref(first)).message(2, ref(second)))
                .message(13, cue(first, text)).message(13, cue(second, shown)).data
        }
        let song = "Libraries/Main/PPU Welcome.pro"
        put("Media/Assets/ppu-one.png", Data([1, 1, 1]))
        put("Media/Assets/ppu-two.png", Data([2, 2, 2]))
        put("Media/Assets/ppu-odd.xyz", Data([3]))
        put(song, deck("Welcome in", picture: "ppu-one.png"))
        put("Libraries/Main/PPU Odd.pro", deck("Odd file", picture: "ppu-odd.xyz"))
        let elsewhere = fm.temporaryDirectory.appendingPathComponent("ppu-elsewhere-\(UUID().uuidString).png")
        try? Data([5, 5]).write(to: elsewhere)
        let item = PBOut().string(2, "PPU Welcome").message(4, PBOut().message(1, PBOut().string(1, "file:///nowhere/x.pro").message(4, PBOut().string(2, song))))
        let loop = PBOut().string(2, "Loop").message(5, PBOut().message(10, PBOut().message(20, PBOut().message(5, PBOut().message(2, file("ppu-two.png"))))))
        put("Playlists/Library", PBOut().message(3, PBOut().message(12, PBOut().message(1, PBOut().string(2, "PPU Before Service")
            .message(13, PBOut().message(1, loop).message(1, item))))).data)
        put("Playlists/Media", PBOut().message(3, PBOut().message(1, PBOut().string(1, elsewhere.absoluteString))).data)
        let source = ProPresenterLibrary.Source(workspace: ws, libraries: ws.appendingPathComponent("Libraries"))
        func welcome() -> Presentation? { store.presentations.first { $0.name == "PPU Welcome" } }
        func list() -> [PlaylistItem] { store.show.playlists.first { $0.name == "PPU Before Service" }?.items ?? [] }
        func picture(_ p: Presentation?) -> MediaRef? { p?.groups.first?.slides.last?.elements.first?.media }

        var r = await ProPresenterLibrary.run(source, mediaFolder: true)
        let inside = store.mediaDir.standardizedFileURL.path + "/"
        check("ppu.pictureOnSlide", picture(welcome())?.name == "ppu-one.png" && picture(welcome())?.path.hasPrefix(inside) == true
              && welcome()?.groups.first?.slides.last?.elements.first?.box == .full)
        check("ppu.wordsFollowTheme", welcome()?.groups.first?.slides.first?.elements.first?.style == nil)
        check("ppu.playlistMedia", list().compactMap(ProPresenterUpdate.key).first == "m:ppu-two.png" && list().count == 2)
        check("ppu.binFromElsewhere", store.show.media.contains { $0.name == elsewhere.lastPathComponent && $0.path.hasPrefix(inside) })
        check("ppu.oddFileTold", r.check.contains { $0.contains("ppu-odd.xyz") && $0.contains("can't show") })
        check("ppu.reportSaved", r.file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains("PPU Welcome") == true)

        // As the first version of the import left it: no picture on the slide, none in the playlist, no record.
        guard var old = welcome(), old.groups.first?.slides.count == 2 else { check("ppu.pictureAdded", false); return }
        old.groups[0].slides[1].elements = []
        old.groups[0].slides[0].actions = [.clearAll]
        store.update(old, modified: old.modified)
        store.editShow { s in for i in s.playlists.indices where s.playlists[i].name == "PPU Before Service" { s.playlists[i].items.removeFirst() } }
        try? fm.removeItem(at: recordFile)
        r = await ProPresenterLibrary.run(source, mediaFolder: true)
        check("ppu.pictureAdded", welcome()?.id == old.id && picture(welcome())?.name == "ppu-one.png" && r.lines.contains { $0.contains("1 updated") })
        check("ppu.actionsKept", welcome()?.groups[0].slides[0].actions == [.clearAll])
        check("ppu.playlistFilled", list().compactMap(ProPresenterUpdate.key) == ["m:ppu-two.png", "p:" + old.id.uuidString])

        // Nothing new: nothing changes. Something taken out of a playlist here stays out.
        store.editShow { s in for i in s.playlists.indices where s.playlists[i].name == "PPU Before Service" { s.playlists[i].items.removeFirst() } }
        let still = welcome()
        r = await ProPresenterLibrary.run(source, mediaFolder: true)
        check("ppu.nothingNew", welcome() == still && list().count == 1 && !r.lines.contains { $0.contains("updated") })

        // The picture swapped in ProPresenter, then a new one saved under the same file name.
        put(song, deck("Welcome in", picture: "ppu-two.png"))
        _ = await ProPresenterLibrary.run(source, mediaFolder: true)
        check("ppu.pictureSwapped", welcome()?.id == old.id && picture(welcome())?.name == "ppu-two.png")
        put("Media/Assets/ppu-two.png", Data([9, 9, 9, 9]))
        _ = await ProPresenterLibrary.run(source, mediaFolder: true)
        check("ppu.sameNameNewPicture", picture(welcome()).flatMap { try? Data(contentsOf: $0.url) } == Data([9, 9, 9, 9]))

        // Changed on both sides: this one stays, and the report says so.
        if var mine = welcome() {
            mine.groups[0].slides[0].elements[0].text = "Changed here"
            store.update(mine)
            put(song, deck("Changed there", picture: "ppu-one.png"))
            r = await ProPresenterLibrary.run(source, mediaFolder: true)
            check("ppu.mineKept", welcome()?.groups[0].slides[0].elements[0].text == "Changed here" && r.check.contains { $0.hasPrefix("PPU Welcome is different") })
        } else { check("ppu.mineKept", false) }

        // A presentation that only shares the name is never replaced.
        let stranger = Presentation(name: "x", groups: [SlideGroup(name: "Verse 1", color: .black, slides: [.text("Other words")])])
        if let theirs = try? ProPresenterImport.presentation(from: deck("Welcome in", picture: "none.png")) {
            var newer = theirs
            newer.modified = Date().addingTimeInterval(1000)
            let step = ProPresenterUpdate.step(existing: stranger, incoming: newer, stamp: nil, lossy: false)
            check("ppu.strangerKept", step != .update && step != .same)
        } else { check("ppu.strangerKept", false) }

        // The library used last is the newer of two.
        let other = ws.appendingPathComponent("Other")
        try? fm.createDirectory(at: other.appendingPathComponent("Libraries/Main"), withIntermediateDirectories: true)
        for path in ["Libraries", "Libraries/Main"] {
            try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: other.appendingPathComponent(path).path)
        }
        check("ppu.newerLibrary", ProPresenterPlaylists.lastUsed(ws) > ProPresenterPlaylists.lastUsed(other))
        check("ppu.namesNotHere", ProPresenterLibrary.notHere(["PPU Welcome", "PPU Nowhere"]) == ["PPU Nowhere"])

        for p in store.presentations where !before.contains(p.id) { store.delete(p.id) }
        store.editShow { $0 = keepShow }
        for u in [recordFile, ws, elsewhere, store.root.appendingPathComponent("ProPresenter import report.txt")] { try? fm.removeItem(at: u) }
    }
}
#endif
