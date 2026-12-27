import SwiftUI

// The big slide editor's right side: every option for the slide, sorted into tabs, so the slide itself keeps
// the middle of the window.

/// What each tab is for. The one last used is kept between launches.
enum EditorTab: String, CaseIterable {
    case object, slide, build, actions, media, all

    var title: String {
        switch self {
        case .object: "Object"
        case .slide: "Slide"
        case .build: "Build"
        case .actions: "Actions"
        case .media: "Media"
        case .all: "All slides"
        }
    }

    var icon: String {
        switch self {
        case .object: "textformat"
        case .slide: "rectangle"
        case .build: "sparkles"
        case .actions: "bolt"
        case .media: "photo.on.rectangle"
        case .all: "rectangle.stack"
        }
    }

    /// Picking something on the slide shows its options, except on a tab that is being worked in: Build, Actions, and
    /// Media, where a dropped picture is picked and the next one is still to come.
    func afterPicking(_ ids: Set<UUID>) -> EditorTab {
        !ids.isEmpty && (self == .slide || self == .all) ? .object : self
    }
}

struct EditorTabs: View {
    @Binding var tab: EditorTab
    @Binding var presentation: Presentation
    /// The slide being edited, nil when there is none.
    var slide: Binding<Slide>?
    @Binding var selection: Set<UUID>
    /// The Build tab's popover for the whole presentation is open.
    @Binding var wholeBuildOpen: Bool
    var theme: Theme
    var whole: WholeBuild
    /// The text box the Build tab works on.
    var buildTarget: UUID?
    var preview: () -> Void
    /// Opens Edit media for an object, or nil for the slide's background.
    var editMedia: (UUID?) -> Void
    var openChords: () -> Void
    var insert: (SlideElement) -> Void
    var store = Store.shared

    var body: some View {
        VStack(spacing: 0) {
            IconTabs(items: EditorTab.allCases.map { ($0, $0.title, $0.icon) }, selection: $tab)
                .background(Signal.surfaceHeader)
            if tab == .media {
                EditorMediaTab(slide: slide, insert: insert)
            } else {
                ScrollView {
                    content
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                // Each tab starts at its top.
                .id(tab)
            }
        }
        .font(Signal.sans(12))
        .background(Signal.surface)
    }

    @ViewBuilder private var content: some View {
        if tab == .all {
            EditorAllSlidesTab(presentation: $presentation)
        } else if let slide {
            switch tab {
            case .object: objectTab(slide)
            case .slide: EditorSlideTab(slide: slide, presentation: presentation, editBackground: { editMedia(nil) }).id(slide.wrappedValue.id)
            case .build: buildTab(slide)
            case .actions: actionsTab(slide)
            case .media, .all: EmptyView()
            }
        } else {
            hint("Choose a slide on the left.")
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(Signal.bodySm).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// An object by its id rather than its place, so a delete or an undo can't leave a control on the wrong one.
    static func element(_ e: SlideElement, in slide: Binding<Slide>) -> Binding<SlideElement> {
        Binding(get: { slide.wrappedValue.elements.first { $0.id == e.id } ?? e },
                set: { v in if let i = slide.wrappedValue.elements.firstIndex(where: { $0.id == e.id }) { slide.wrappedValue.elements[i] = v } })
    }

    /// What the Object tab shows: the picked object, or the only one there is.
    static func shown(_ slide: Slide, _ selection: Set<UUID>) -> SlideElement? {
        let picked = slide.elements.filter { selection.contains($0.id) }
        if picked.isEmpty { return slide.elements.count == 1 ? slide.elements[0] : nil }
        return picked.count == 1 ? picked[0] : nil
    }

    @ViewBuilder private func objectTab(_ slide: Binding<Slide>) -> some View {
        if let e = Self.shown(slide.wrappedValue, selection) {
            ObjectInspector(element: Self.element(e, in: slide), theme: theme,
                            onDelete: { slide.wrappedValue.elements.removeAll { $0.id == e.id }; selection.remove(e.id) },
                            onEditMedia: { editMedia(e.id) }, previewBuild: preview, whole: whole, part: .object)
                .id(e.id)
        } else if selection.count > 1 {
            hint("\(selection.count) objects picked. Drag them together, or use Align and Arrange above the slide.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                hint(slide.wrappedValue.elements.isEmpty
                     ? "Nothing on this slide yet. Drop a picture or video on it, or add text, a shape or media above it."
                     : "Click something on the slide to change it.")
                hint("Drag to move, dots to size, double-click words to type. Shift keeps the shape, Command turns off snapping, and the arrow keys nudge.")
            }
        }
    }

    @ViewBuilder private func buildTab(_ slide: Binding<Slide>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                PresentationBuildButton(presentation: $presentation, open: $wholeBuildOpen, preview: preview).fixedSize()
                Spacer()
                Button(action: preview) { Label("Play", systemImage: "play.fill") }
                    .help("Plays this slide's build on the slide, as the screens will")
            }
            hint("How the words arrive. The button above sets it for the whole \(whole.name), the card below for this slide.")
            if let e = slide.wrappedValue.elements.first(where: { $0.id == buildTarget }) {
                ElementBuildCard(element: Self.element(e, in: slide), theme: theme, preview: preview, whole: whole).id(e.id)
            } else {
                hint("This slide has no words to build.")
            }
        }
    }

    @ViewBuilder private func actionsTab(_ slide: Binding<Slide>) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Caps("When this slide goes live")
                ActionListEditor(actions: slide.actions)
            }
            if presentation.kind == .song || slide.wrappedValue.chords != nil {
                Hairline()
                ChordEditor(slide: slide, presentation: presentation, openFull: openChords)
            }
        }
        .id(slide.wrappedValue.id)
    }
}

/// The slide's own settings: how it is named, its background, sound, timing, transitions and stage notes.
struct EditorSlideTab: View {
    @Binding var slide: Slide
    var presentation: Presentation
    var editBackground: () -> Void
    var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Label", text: $slide.label).textFieldStyle(.roundedBorder).help("A short note on the slide's thumbnail")
                Toggle("Enabled", isOn: $slide.enabled).toggleStyle(.checkbox).help("A disabled slide is skipped")
                HStack {
                    Toggle("Move on after", isOn: Binding(get: { slide.autoAdvance != nil }, set: { slide.autoAdvance = $0 ? 8 : nil })).toggleStyle(.checkbox)
                    if slide.autoAdvance != nil {
                        TextField("", value: Binding(get: { slide.autoAdvance ?? 8 }, set: { slide.autoAdvance = max(0.5, $0) }), format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 52)
                        Text("seconds")
                    }
                }
            }
            Hairline()
            background
            Hairline()
            sound
            Hairline()
            InheritedTransitionEditor(title: "Words come in with", transition: $slide.transition,
                                      inherited: presentation.slideTransition ?? store.show.slideTransition,
                                      inheritedFrom: presentation.slideTransition == nil ? "the show's" : "this presentation's", opaque: false)
            if slide.media != nil {
                InheritedTransitionEditor(title: "Its background comes in with", transition: $slide.mediaTransition,
                                          inherited: presentation.mediaTransition ?? store.show.mediaTransition,
                                          inheritedFrom: presentation.mediaTransition == nil ? "the show's" : "this presentation's")
            }
            Hairline()
            VStack(alignment: .leading, spacing: 6) {
                Caps("Notes for the stage")
                TextEditor(text: $slide.notes).font(Signal.sans(13)).scrollContentBackground(.hidden)
                    .frame(minHeight: 90)
                    .padding(6).background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
            }
        }
    }

    private var background: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Background")
            HStack {
                Toggle("Color", isOn: Binding(get: { slide.background != nil }, set: { slide.background = $0 ? .black : nil })).toggleStyle(.checkbox)
                if let bg = slide.background {
                    ColorPicker("", selection: Binding(get: { bg.color }, set: { slide.background = RGBA($0) })).labelsHidden()
                }
            }
            .help("A color behind this slide's objects, over the theme's background")
            Picker("Picture or video", selection: $slide.media) {
                Text("None").tag(MediaRef?.none)
                ForEach(store.show.media.filter { $0.kind != .audio }) { Text($0.name).tag(Optional($0)) }
                if let m = slide.media, !store.show.media.contains(m) { Text(m.name).tag(Optional(m)) }
            }
            .help("Fills the screen behind the words, starting when this slide goes live")
            HStack {
                Button("Choose a file…") {
                    if let path = pickFile(), let m = MediaRef.from(url: URL(fileURLWithPath: path)), m.kind != .audio { slide.media = m }
                }
                if slide.media != nil { Button("Edit…", action: editBackground) }
            }
        }
    }

    private var sound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Sound")
            Picker("Plays", selection: $slide.audio) {
                Text("None").tag(MediaRef?.none)
                ForEach(store.show.media.filter { $0.kind == .audio }) { Text($0.name).tag(Optional($0)) }
                if let a = slide.audio, !store.show.media.contains(a) { Text(a.name).tag(Optional(a)) }
            }
            HStack {
                Button("Choose a file…") {
                    let panel = NSOpenPanel(); panel.allowedContentTypes = [.audio]
                    if panel.runModal() == .OK, let u = panel.url, let m = MediaRef.from(url: u) { slide.audio = m }
                }
                if let a = slide.audio {
                    Toggle("Loop", isOn: Binding(get: { a.loop }, set: { slide.audio?.loop = $0 })).toggleStyle(.checkbox)
                }
            }
            Text("It starts when this slide goes live and keeps playing until it ends, is cleared, or another slide plays a sound.")
                .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What every slide shares: type, theme, order, transitions and the song's copyright.
struct EditorAllSlidesTab: View {
    @Binding var presentation: Presentation
    var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Type", selection: Binding(get: { presentation.kind }, set: { k in
                    presentation.kind = k
                    if k == .announcement { presentation.loops = true }
                })) {
                    ForEach(PresentationKind.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                .help("Announcements play on the Announcements layer, everything else on the Slide layer")
                HStack {
                    Text("Theme")
                    ThemePicker(presentation: presentation) { presentation.themeID = $0 }
                }
                HStack {
                    Toggle("Loop", isOn: $presentation.loops).toggleStyle(.checkbox).help("Go back to the first slide after the last one")
                    Spacer()
                    AdvanceMenu(presentation: $presentation)
                }
            }
            Hairline()
            ArrangementBuilder(presentation: $presentation, compact: true)
            Hairline()
            InheritedTransitionEditor(title: "Slides (words)", transition: $presentation.slideTransition,
                                      inherited: store.show.slideTransition, inheritedFrom: "the show's", opaque: false)
            InheritedTransitionEditor(title: "Media its slides fire", transition: $presentation.mediaTransition,
                                      inherited: store.show.mediaTransition, inheritedFrom: "the show's")
            Hairline()
            copyright
        }
    }

    private var copyright: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Copyright")
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                field("Author", $presentation.ccli.author)
                field("Publisher", $presentation.ccli.publisher)
                field("Year", $presentation.ccli.copyrightYear)
                field("CCLI number", $presentation.ccli.songNumber)
            }
            Text("Saved with it, not shown on the screens. Planning Center songs are matched by the CCLI number.")
                .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        GridRow {
            Text(label).foregroundStyle(Signal.inkMuted)
            TextField("", text: text).textFieldStyle(.roundedBorder)
        }
    }
}

/// The media bin beside the slide: drag a picture or video onto it, or double-click to put it in the middle.
struct EditorMediaTab: View {
    var slide: Binding<Slide>?
    var insert: (SlideElement) -> Void
    var store = Store.shared
    var library = MediaLibrary.shared
    @State private var search = ""
    @State private var targeted = false

    private var items: [MediaRef] {
        store.show.media.filter { ($0.kind == .image || $0.kind == .video) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Find a picture or video", text: $search).textFieldStyle(.roundedBorder)
                    Button("Choose a file…") {
                        guard let path = pickFile(), let m = MediaRef.from(url: URL(fileURLWithPath: path)), m.kind != .audio else { return }
                        store.addToMediaBin([m])
                        put(m)
                    }
                }
                Text("Drag one onto the slide, or double-click it. Files from Finder can go straight onto the slide too.")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            Hairline()
            ScrollView {
                if items.isEmpty {
                    Text(search.isEmpty ? "No pictures or videos yet. Drop some here." : "Nothing called \"\(search)\"")
                        .foregroundStyle(Signal.inkSubtle).frame(maxWidth: .infinity).padding(30)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 12) {
                    ForEach(items) { tile($0) }
                }
                .padding(14)
            }
        }
        .background(targeted ? Signal.accentSoft.opacity(0.3) : .clear)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.compactMap { MediaRef.from(url: $0) }
            store.addToMediaBin(files)
            return !files.isEmpty
        } isTargeted: { targeted = $0 }
    }

    /// In the middle of the slide, as a copy of its own.
    private func put(_ m: MediaRef) {
        var c = m
        c.id = UUID()
        insert(PlacedMedia.element(for: c))
    }

    private func tile(_ m: MediaRef) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Color.black.aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if let img = library.thumb(m) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                    else { Image(systemName: m.kind == .video ? "film" : "photo").foregroundStyle(Signal.inkSubtle) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if m.kind == .video { Image(systemName: "film").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).padding(5) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Signal.line))
            Text(m.name).font(Signal.sans(11)).lineLimit(1).foregroundStyle(Signal.inkMuted)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { put(m) }
        .slideCommand(SlideCommand(title: m.name, media: m))
        .contextMenu {
            Button("Put on the slide") { put(m) }
            if let slide {
                Button("Use as the slide's background") { var c = m; c.id = UUID(); slide.wrappedValue.media = c }
            }
        }
        .help("\(m.name). Drag it onto the slide, or double-click.")
    }
}
