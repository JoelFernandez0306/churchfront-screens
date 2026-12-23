import SwiftUI

/// A picture a sermon slide fires, shown on a stream screen in a framed box
/// beside the speaker instead of over the whole picture, so people watching
/// at home still see who is speaking. A look's screen that has one (usually
/// the stream, keyed over the camera) uses it; other screens show the picture
/// full screen as before.
///
/// The layouts follow common live production practice: a "box" in an upper
/// corner, the way a news programme shows a picture beside the presenter, or
/// a "side third" that fills one side of the frame while the speaker keeps
/// the other (described, for example, at churchproduction.com,
/// "How to add graphics to your live stream").
struct PictureBox: Codable, Hashable {
    enum Place: String, Codable, CaseIterable {
        case topRight, topLeft, right, left
        var title: String {
            switch self {
            case .topRight: "Box, top right"
            case .topLeft: "Box, top left"
            case .right: "Right side"
            case .left: "Left side"
            }
        }
    }

    var place: Place = .topRight
    /// The box's width on the 1920 by 1080 canvas; the height follows the picture.
    var width: Double = 760
    var margin: Double = 64
    var corner: Double = 12
    var border: RGBA? = RGBA(r: 1, g: 1, b: 1, a: 0.9)
    var borderWidth: Double = 5
    var shadow = true

    init(place: Place = .topRight) {
        self.place = place
        if place == .right || place == .left { width = 900 }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PictureBox()
        place = (try? c.decode(Place.self, forKey: .place)) ?? d.place
        width = (try? c.decode(Double.self, forKey: .width)) ?? d.width
        margin = (try? c.decode(Double.self, forKey: .margin)) ?? d.margin
        corner = (try? c.decode(Double.self, forKey: .corner)) ?? d.corner
        border = c.contains(.border) ? (try? c.decode(RGBA.self, forKey: .border)) : d.border
        borderWidth = (try? c.decode(Double.self, forKey: .borderWidth)) ?? d.borderWidth
        shadow = (try? c.decode(Bool.self, forKey: .shadow)) ?? d.shadow
    }

    private enum CodingKeys: String, CodingKey { case place, width, margin, corner, border, borderWidth, shadow }

    /// No border is written as null: left out, it would read back as the default one.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(place, forKey: .place)
        try c.encode(width, forKey: .width)
        try c.encode(margin, forKey: .margin)
        try c.encode(corner, forKey: .corner)
        try c.encode(border, forKey: .border)
        try c.encode(borderWidth, forKey: .borderWidth)
        try c.encode(shadow, forKey: .shadow)
    }

    /// Where a picture of this shape goes on the canvas. A box keeps the
    /// picture's shape at the box's width; a side fills its side's height
    /// and narrows to the picture.
    func frame(aspect: Double, canvas: CGSize = canvasSize) -> CGRect {
        let a = aspect > 0.05 ? aspect : 16.0 / 9.0
        let maxW = min(width, canvas.width - margin * 2)
        let maxH = canvas.height - margin * 2
        var w = maxW, h = maxW / a
        if place == .right || place == .left {
            // A side: as tall as fits, never wider than its width.
            h = min(maxH, maxW / a)
            w = h * a
        } else if h > maxH * 0.6 {
            // A box stays in the upper part of the frame, clear of the lower third.
            h = maxH * 0.6; w = h * a
        }
        let x: Double
        switch place {
        case .topRight, .right: x = canvas.width - margin - w
        case .topLeft, .left: x = margin
        }
        let y = (place == .right || place == .left) ? (canvas.height - h) / 2 : margin
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

@MainActor
enum StreamLayout {
    /// A Bible reference on a line of its own: "John 3:16", "1 Corinthians 13:4-7", "Psalm 23:1 NIV".
    nonisolated static let referencePattern = #"^([1-3]\s?)?[A-Z][A-Za-z]+(\s(of\s)?[A-Z][A-Za-z]+)*\.?\s\d{1,3}(:\d{1,3}([-–]\d{1,3}(:\d{1,3})?)?)?(\s?[,;]\s?\d{1,3}([-–]\d{1,3})?)*(\s\(?[A-Z]{2,5}\)?)?$"#

    /// Whether a slide shows scripture: in a scripture presentation, in a group named for
    /// scripture, or with a Bible reference as its first or last line.
    static func isScripture(presentation p: Presentation?, slide ps: PlaySlide?) -> Bool {
        if p?.kind == .scripture { return true }
        guard let ps else { return false }
        let group = ps.group.name.lowercased()
        if ["scripture", "reading", "verse of", "bible"].contains(where: { group.hasPrefix($0) }) { return true }
        return hasReference(ps.slide.flattened.plainText)
    }

    nonisolated static func hasReference(_ text: String) -> Bool {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count >= 2 else { return false }
        return [lines.first!, lines.last!].contains { $0.range(of: referencePattern, options: .regularExpression) != nil }
    }

    /// The lower third a screen's look shows the live words in: its scripture lower third
    /// for scripture, when it has one, otherwise its lower third.
    static func lowerThird(_ look: ScreenLook, presentation p: Presentation?, slide ps: PlaySlide?) -> LowerThird? {
        if let cue = CameraCues.shared.showing, look.lowerThirdID == cue.words.id { return cue.words }
        let all = Store.shared.show.lowerThirds
        if let id = look.scriptureLowerThirdID, isScripture(presentation: p, slide: ps),
           let lt = all.first(where: { $0.id == id }) { return lt }
        return all.first { $0.id == look.lowerThirdID }
    }

    /// The live picture a screen shows in its picture box instead of full screen: a picture
    /// (not a video or a background loop) that the live sermon slide fired.
    static func boxedPicture(_ look: ScreenLook) -> (MediaRef, PictureBox)? {
        let live = Live.shared
        guard let box = look.pictureBox, look.layers.contains(.media), let m = live.media, m.kind == .image,
              let ps = live.currentSlide, let fired = ps.slide.media, fired.path == m.path,
              let p = live.presentation(for: live.slide), p.kind == .message else { return nil }
        return (m, box)
    }
}

/// A boxed picture, drawn on the 1920 by 1080 canvas with everything around it clear.
struct PictureBoxView: View {
    var media: MediaRef
    var box: PictureBox

    var body: some View {
        let img = ImageCache.shared.image(media.path)
        let aspect = img.map { Double($0.size.width / max(1, $0.size.height)) } ?? 16.0 / 9.0
        let r = box.frame(aspect: aspect)
        return ZStack(alignment: .topLeading) {
            Color.clear
            Group {
                if let img {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.black
                }
            }
            .frame(width: r.width, height: r.height)
            .clipShape(RoundedRectangle(cornerRadius: box.corner))
            .overlay {
                if let b = box.border, box.borderWidth > 0 {
                    RoundedRectangle(cornerRadius: box.corner).strokeBorder(b.color, lineWidth: box.borderWidth)
                }
            }
            .shadow(color: .black.opacity(box.shadow ? 0.45 : 0), radius: 24, y: 8)
            .offset(x: r.minX, y: r.minY)
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }
}

/// A boxed picture as an output's snapshot holds it.
struct PictureBoxShown: Equatable {
    var media: MediaRef
    var box: PictureBox
}
