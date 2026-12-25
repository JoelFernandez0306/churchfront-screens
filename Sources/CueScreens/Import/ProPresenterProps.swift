import Foundation

/// ProPresenter 7's props, read from a workspace's Configuration/Props file, so a prop comes over as what it
/// is made of (its video, pictures, words and colors) and not only the picture the network API gives. The file
/// is only read, never changed.
///
/// Its layout, as found in a church's own ProPresenter 7 file: field 2 repeats, one cue per prop, with the
/// same cue, action and slide shapes as a presentation (see `ProPresenterImport`), except that the action's
/// slide (23) holds the prop in field 3, its base slide in 3.1. In a base slide, 4 says the background color (5) is
/// drawn. Objects are listed front to back. In an object: 4 rotation, 5 opacity, 9 fill {1 color, 3 media,
/// 4 on}. Fill media: 2 url, then 5 a picture or 6 a video, each {1 drawing {1 scaling, 5 natural size,
/// 12 effects {2 on}}}; a video's 3 is its playback {2 in, 3 out, 11 length, 12 loops}.
enum ProPresenterProps {
    struct Entry: @unchecked Sendable {
        var id: String                       // ProPresenter's own id, which its network API also takes
        var name: String
        var objects: [SlideElement] = []     // back to front, as this app draws them
        var hasVideo = false
        /// Everything in it is drawn here just as ProPresenter draws it: no words (fonts wrap differently),
        /// color effects or unusual scaling.
        var exact = true
        var missing: [String] = []           // media files not on this Mac
    }

    static func file(in workspace: URL) -> URL { workspace.appendingPathComponent("Configuration/Props") }

    /// The props in a workspace, their media copied into `mediaDir`; nil when it has no props file.
    static func load(workspace: URL, mediaDir: URL) -> [Entry]? {
        guard let data = try? Data(contentsOf: file(in: workspace)) else { return nil }
        let copier = MediaCopier(into: mediaDir)
        return read(data, workspace: workspace).map { entry in
            var e = entry
            for i in e.objects.indices {
                if let path = e.objects[i].media?.path, let copy = copier.copy(path) { e.objects[i].media?.path = copy }
                if case .media(var m)? = e.objects[i].source, let copy = copier.copy(m.path) {
                    m.path = copy
                    e.objects[i].source = .media(m)
                }
            }
            return e
        }
    }

    static func read(_ data: Data, workspace: URL?) -> [Entry] {
        PBMessage(data).messages(2).compactMap { cue in
            guard let base = cue.messages(10).lazy.compactMap({ $0.at(23, 3, 1) }).first else { return nil }
            let title = ProPresenterImport.nonEmpty(cue.string(2)) ?? "Prop"
            var e = Entry(id: cue.message(1)?.string(1) ?? "", name: title)
            read(base, into: &e, workspace: workspace)
            return e
        }
    }

    private static func read(_ base: PBMessage, into e: inout Entry, workspace: URL?) {
        let lost = MissingMedia()
        let found = ProPresenterObjects.read(base, media: MediaResolver(presentationURL: nil, workspace: workspace, missing: lost), silent: true)
        if let color = found.background {
            var back = SlideElement(kind: .shape, box: .full, fill: color)
            back.name = "Background"
            e.objects.append(back)
        }
        e.objects += found.elements
        e.hasVideo = found.hasVideo
        e.exact = found.exact
        e.missing = lost.paths + lost.unsupported
    }
}

/// The objects on a ProPresenter slide or prop, which share one layout (see `ProPresenterProps`).
enum ProPresenterObjects {
    struct Found {
        var elements: [SlideElement] = []    // back to front, as this app draws them
        var background: RGBA?                // the color behind them, when it is drawn
        var hasVideo = false
        var hasMedia = false
        var exact = true                     // see `ProPresenterProps.Entry`
    }

    /// Everything on a slide that has a picture or video placed on it; nil for a slide of words alone, which
    /// follows its theme instead, and when none of its pictures can be found.
    static func pictures(_ base: PBMessage, media: MediaResolver) -> Found? {
        guard base.messages(1).contains(where: { $0.at(1, 9)?.bool(4) == true && $0.at(1, 9, 3) != nil }) else { return nil }
        let found = read(base, media: media, silent: false)
        return found.hasMedia ? found : nil
    }

    static func read(_ base: PBMessage, media resolver: MediaResolver, silent: Bool) -> Found {
        var e = Found()
        let size = base.message(6)
        let sx = canvasSize.width / (ProPresenterImport.positive(size?.double(1)) ?? canvasSize.width)
        let sy = canvasSize.height / (ProPresenterImport.positive(size?.double(2)) ?? canvasSize.height)
        let canvas = CGRect(origin: .zero, size: canvasSize)
        if base.bool(4) == true { e.background = base.message(5).flatMap(ProPresenterImport.color(from:)) ?? .black }

        for g in base.messages(1).reversed().compactMap({ $0.message(1) }) {
            let b = g.message(3)
            let box = Box(x: (b?.message(1)?.double(1) ?? 0) * sx, y: (b?.message(1)?.double(2) ?? 0) * sy,
                          w: (b?.message(2)?.double(1) ?? 0) * sx, h: (b?.message(2)?.double(2) ?? 0) * sy)
            // Objects parked outside the slide never show.
            guard box.w > 0, box.h > 0, canvas.intersects(CGRect(x: box.x, y: box.y, width: box.w, height: box.h)) else { continue }

            let fill = g.message(9)
            let filled = fill?.bool(4) == true
            let color = filled ? fill?.message(1).flatMap(ProPresenterImport.color(from:)) : nil
            var media: MediaRef?
            if filled, let m = fill?.message(3) {
                media = resolver.resolve(media: m).map { adjusted($0, m, box: box, silent: silent, exact: &e.exact) }
                if media != nil { e.hasMedia = true }
                if media?.kind == .video { e.hasVideo = true }
            }

            var o: SlideElement
            if let words = g.message(13).flatMap({ ProPresenterImport.words($0, scale: min(sx, sy)) }) {
                o = SlideElement(text: words.text, box: box, style: words.style, fill: color)
                if let media { o.source = .media(media) }
                e.exact = false
            } else if let media {
                o = SlideElement(kind: .media, box: box, media: media)
            } else if let color {
                o = SlideElement(kind: .shape, box: box, fill: color)
            } else { continue }
            o.rotation = (g.double(4) ?? 0).truncatingRemainder(dividingBy: 360)
            o.opacity = ProPresenterImport.clamp(g.double(5) ?? 1)
            e.elements.append(o)
        }
        return e
    }

    /// The file as ProPresenter plays it: how it fits its box, and a video's trim and loop. Overlays are silent.
    private static func adjusted(_ ref: MediaRef, _ m: PBMessage, box: Box, silent: Bool, exact: inout Bool) -> MediaRef {
        var ref = ref
        var a = MediaAdjust()
        let detail = m.message(ref.kind == .video ? 6 : 5)
        let drawing = detail?.message(1)
        let scaling = drawing?.int(1) ?? 0
        // 0 fits, as every untouched object has it. The others follow the order of ProPresenter's own menu.
        a.scaling = scaling == 1 ? .fill : (scaling == 2 ? .stretch : .fit)
        if scaling != 0 {
            let w = drawing?.message(5)?.double(1) ?? 0, h = drawing?.message(5)?.double(2) ?? 0
            let sameShape = h > 0 && abs((w / h) / (box.w / box.h) - 1) < 0.01
            if !sameShape { exact = false }
        }
        if drawing?.messages(12).contains(where: { $0.bool(2) == true }) == true { exact = false }
        if ref.kind == .video, let play = detail?.message(3) {
            if silent { ref.muted = true }
            ref.loop = play.bool(12) == true
            a.inPoint = max(0, play.double(2) ?? 0)
            if let out = play.double(3), let length = play.double(11), out > a.inPoint, out < length - 0.05 { a.outPoint = out }
        }
        ref.adjust = a
        return ref
    }
}
