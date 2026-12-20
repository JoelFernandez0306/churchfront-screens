import SwiftUI

/// A slide's picture or video, by where it lives: the slide's own full-screen media, or an object on it.
struct SlideMediaTarget: Identifiable, Hashable {
    var presentationID: UUID
    var slideID: UUID
    var elementID: UUID?
    var id: String { "\(slideID)-\(elementID?.uuidString ?? "bg")" }
}

/// Edit media for a slide's picture or video straight from the slide grid, without going to Edit mode.
/// Every change is saved to the slide as it is made.
struct SlideMediaEditor: View {
    var target: SlideMediaTarget
    var store = Store.shared

    private var slide: Slide? {
        store.presentation(target.presentationID)?.groups.lazy.flatMap(\.slides).first { $0.id == target.slideID }
    }

    var body: some View {
        if let s = slide, let m = Self.media(in: s, target.elementID) {
            MediaEditorSheet(media: Binding(get: { slide.flatMap { Self.media(in: $0, target.elementID) } ?? m },
                                            set: { v in store.editSlide(target.slideID, in: target.presentationID) { Self.set(v, in: &$0, target.elementID) } }),
                             placedSize: target.elementID.flatMap { id in s.elements.first { $0.id == id } }.map { CGSize(width: $0.box.w, height: $0.box.h) })
        } else {
            Text("This picture is no longer on the slide.").padding(30)
        }
    }

    static func media(in s: Slide, _ element: UUID?) -> MediaRef? {
        guard let element else { return s.media }
        return s.elements.first { $0.id == element }?.media
    }

    static func set(_ m: MediaRef, in s: inout Slide, _ element: UUID?) {
        guard let element else { s.media = m; return }
        if let i = s.elements.firstIndex(where: { $0.id == element }) { s.elements[i].media = m }
    }
}
