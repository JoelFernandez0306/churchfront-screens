import SwiftUI

/// The slide menu's "Slide name": pick Verse, Chorus, Bridge... for a slide, or for its whole section,
/// without opening Edit mode.
struct SlideNameMenu: View {
    var presentation: Presentation
    var ps: PlaySlide
    /// Asks for a name that is not in the list.
    var other: (SlideNaming) -> Void

    var body: some View {
        Menu("Slide name") {
            names(whole: false)
            if ps.group.slides.count > 1 {
                Divider()
                Menu("All \(ps.group.slides.count) slides in \(ps.group.name)") { names(whole: true) }
            }
        }
    }

    @ViewBuilder private func names(whole: Bool) -> some View {
        let used = presentation.usedSectionNames
        let taken = Set(used.map { $0.lowercased() })
        ForEach(used, id: \.self) { pick($0, whole) }
        if !used.isEmpty { Divider() }
        ForEach(presentation.commonSectionNames.filter { !taken.contains($0.lowercased()) }, id: \.self) { pick($0, whole) }
        Divider()
        Button("Other…") {
            guard UIState.shared.allows(.editSlides) else { return }
            other(SlideNaming(presentationID: presentation.id, slideID: ps.slide.id, whole: whole, text: current))
        }
    }

    /// What the grid shows under the slide.
    private var current: String { ps.slide.label.isEmpty ? ps.group.name : ps.slide.label }

    private func pick(_ name: String, _ whole: Bool) -> some View {
        Button(name.caseInsensitiveCompare(current) == .orderedSame ? "✓ \(name)" : name) {
            guard UIState.shared.allows(.editSlides) else { return }
            SlideNaming(presentationID: presentation.id, slideID: ps.slide.id, whole: whole, text: name).apply()
        }
    }
}

/// A name for a slide, or for the section it is in.
struct SlideNaming {
    var presentationID: UUID
    var slideID: UUID
    var whole: Bool
    var text: String

    /// One undo step. Reads the presentation again, since the menu may have been open a while.
    @MainActor func apply() {
        guard var p = Store.shared.presentation(presentationID) else { return }
        if whole ? p.nameSection(of: slideID, text) : p.nameSlide(slideID, text) { Store.shared.update(p) }
    }
}

/// The box that "Other…" opens.
struct SlideNamePrompt: ViewModifier {
    @Binding var naming: SlideNaming?

    func body(content: Content) -> some View {
        content.alert(naming?.whole == true ? "Name this section" : "Name this slide",
                      isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: Binding(get: { naming?.text ?? "" }, set: { naming?.text = $0 }))
            Button("Cancel", role: .cancel) { naming = nil }
            Button("Save") { naming?.apply(); naming = nil }
        }
    }
}
