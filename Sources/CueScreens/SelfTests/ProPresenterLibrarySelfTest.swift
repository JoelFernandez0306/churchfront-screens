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

        // Props become overlays: the media file of the same name when there is one, else ProPresenter's picture.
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
        store.editShow { $0.playlists = keepPlaylists; $0.media = keepMedia }
        try? fm.removeItem(at: usb)
    }
}
#endif
