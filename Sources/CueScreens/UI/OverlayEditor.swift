import SwiftUI

/// The big editor for overlays: every overlay on the left, the one being edited large in the middle, its options in
/// tabs on the right. It has the window, like the slide editor. What it changes shows at once on a screen that is
/// showing the overlay, and the header says when one is.
@MainActor struct OverlayEditorView: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared
    var live = Live.shared

    enum Tab: String, CaseIterable {
        case object, overlay, media
        var title: String { switch self { case .object: "Object"; case .overlay: "Overlay"; case .media: "Media" } }
        var icon: String { switch self { case .object: "textformat"; case .overlay: "square.on.square"; case .media: "photo.on.rectangle" } }
    }

    @AppStorage("overlayEditorTab") private var tab = Tab.object
    @State private var selection: Set<UUID> = []
    @State private var snapping = true
    @State private var guides = false
    @State private var previewStart: Date?
    @State private var editingMedia: MediaPick?
    @State private var dropping = false
    // Undo: snapshots of every overlay, so a deleted one comes back too. A burst of changes is one step.
    @State private var undoStack: [[Prop]] = []
    @State private var redoStack: [[Prop]] = []
    @State private var lastChange = Date.distantPast
    @State private var restoring = false
    @State private var hooksID = UUID()

    /// The picture or video whose Edit media sheet is open.
    private struct MediaPick: Identifiable { let id: UUID }

    private var current: Prop? { store.show.props.first { $0.id == ui.editingOverlay } }
    private var listed: [Prop] {
        CollectionBar.visible(store.show.props, in: store.show.propCollections.first { $0.id == ui.overlayCollection })
    }

    /// An overlay by its id, so a delete or an undo can't leave a control on the wrong one.
    static func binding(_ p: Prop) -> Binding<Prop> {
        Binding(get: { Store.shared.show.props.first { $0.id == p.id } ?? p },
                set: { v in
                    guard Store.shared.show.props.contains(where: { $0.id == p.id }) else { return }
                    Store.shared.editShow { s in if let i = s.props.firstIndex(where: { $0.id == p.id }) { s.props[i] = v } }
                })
    }

    /// The overlay as a slide, for the canvas and its tools.
    static func slide(_ p: Prop) -> Binding<Slide> {
        let overlay = binding(p)
        return Binding(get: { Slide(id: p.id, elements: overlay.wrappedValue.elements) },
                       set: { overlay.wrappedValue.elements = $0.elements })
    }

    /// Which overlay to go to when this one is deleted: the next in the list, else the one before.
    static func neighbor(of id: UUID, in list: [Prop]) -> UUID? {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return list.first?.id }
        return i + 1 < list.count ? list[i + 1].id : (i > 0 ? list[i - 1].id : nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Brand.line)
            HSplitView {
                list
                    .frame(minWidth: 180, idealWidth: 220, maxWidth: 380)
                    .layoutPriority(0)
                stage
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                tabs
                    .frame(minWidth: 352, idealWidth: 368, maxWidth: 560)
                    .layoutPriority(0)
            }
        }
        .sheet(item: $editingMedia) { pick in
            if let p = current, let e = p.elements.first(where: { $0.id == pick.id }), let m = e.media {
                let element = EditorTabs.element(e, in: Self.slide(p))
                MediaEditorSheet(media: Binding(get: { element.wrappedValue.media ?? m }, set: { element.wrappedValue.media = $0 }),
                                 placedSize: CGSize(width: e.box.w, height: e.box.h))
            }
        }
        .onChange(of: ui.editingOverlay) { _, _ in selection = []; previewStart = nil }
        .onChange(of: selection) { _, ids in if tab == .overlay, !ids.isEmpty { tab = .object } }
        .onChange(of: store.show.props) { old, _ in record(old) }
        // Edit > Undo, Redo and Select All reach the editor while it is open.
        .onAppear {
            let hooks = EditorHooks.shared
            hooks.take(hooksID)
            hooks.undo = undo
            hooks.redo = redo
            hooks.selectAll = { selection = Set(current?.elements.map(\.id) ?? []) }
        }
        .onDisappear { EditorHooks.shared.clear(hooksID) }
    }

    // MARK: Undo

    private func record(_ old: [Prop]) {
        if restoring { restoring = false; return }   // the change an undo or redo made
        if Date().timeIntervalSince(lastChange) > 0.8 {
            undoStack.append(old)
            if undoStack.count > 200 { undoStack.removeFirst() }
            redoStack = []
        }
        lastChange = Date()
    }

    private func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(store.show.props)
        restore(prev)
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(store.show.props)
        restore(next)
    }

    private func restore(_ props: [Prop]) {
        restoring = props != store.show.props
        store.editShow { $0.props = props }
        lastChange = .distantPast
        if current == nil { ui.editingOverlay = listed.first?.id ?? ui.editingOverlay }
        selection = selection.intersection(Set(current?.elements.map(\.id) ?? []))
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            if let p = current {
                TextField("Name", text: Self.binding(p).name).textFieldStyle(.plain).font(Brand.font(18, .bold)).frame(minWidth: 180, maxWidth: 320)
                if live.props.contains(p.id) {
                    Label("Showing now", systemImage: "dot.radiowaves.left.and.right")
                        .font(Signal.sans(11, .semibold)).foregroundStyle(Brand.refresh)
                        .help("This overlay is on the screens, so changes show there as you make them")
                }
            } else {
                Text("Overlays").font(Brand.font(18, .bold))
            }
            Spacer()
            PillButton(title: "Done", prominent: true) { ui.closeOverlay() }.help("Close the overlay editor")
        }
        .font(Brand.font(12))
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: Overlays on the left

    private func open(_ id: UUID?) {
        NSApp.keyWindow?.makeFirstResponder(nil)    // a name being typed is finished first
        if let id { ui.editingOverlay = id }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack {
                Caps("Overlays")
                Spacer()
                Menu("Add") {
                    Button("Blank overlay") { open(OverlayTools.addBlank(collection: ui.overlayCollection)) }
                    Button("Picture or video…") { open(OverlayTools.add(media: OverlayTools.pickFiles(), collection: ui.overlayCollection).first) }
                }
                .menuStyle(.borderlessButton).fixedSize().font(Signal.sans(11))
                .help("Add an overlay: a blank one to design, or a picture or video")
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Signal.surfaceHeader)
            Hairline()
            if !store.show.propCollections.isEmpty {
                CollectionBar(noun: "overlays", path: \.propCollections, selected: $ui.overlayCollection)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                Hairline()
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(listed) { p in tile(p).id(p.id) }
                        if listed.isEmpty {
                            Text("No overlays here yet. Press Add, or drop a picture or video.")
                                .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                }
                .onAppear { if let id = ui.editingOverlay { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: ui.editingOverlay) { _, id in if let id { withAnimation { proxy.scrollTo(id) } } }
            }
            .background(dropping ? Signal.accentSoft.opacity(0.3) : .clear)
            // A picture or video dropped on the list becomes an overlay of its own.
            .dropDestination(for: SlideCommand.self) { items, _ in
                let made = OverlayTools.add(media: items.compactMap(\.media), collection: ui.overlayCollection)
                open(made.first)
                return !made.isEmpty
            } isTargeted: { dropping = $0 }
            if let p = current {
                Hairline()
                LayersPanel(slide: Self.slide(p), selection: $selection).frame(height: 180)
            }
        }
        .background(Signal.surface)
    }

    private func tile(_ p: Prop) -> some View {
        let on = p.id == ui.editingOverlay
        return VStack(alignment: .leading, spacing: 4) {
            CanvasFit(background: .black) {
                ZStack(alignment: .topLeading) {
                    ForEach(p.elements) { ElementView(element: $0, theme: store.defaultTheme, useThemeBox: false) }
                }
                .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(on ? Signal.accent : Signal.line, lineWidth: on ? 2 : 1))
            HStack(spacing: 5) {
                if live.props.contains(p.id) { Circle().fill(Brand.refresh).frame(width: 6, height: 6).help("Showing now") }
                Text(p.name).font(Signal.sans(11, on ? .semibold : .regular)).lineLimit(1).foregroundStyle(on ? Signal.ink : Signal.inkMuted)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open(p.id) }
        .contextMenu {
            Button("Duplicate") {
                var copy: UUID?
                store.editShow { copy = OverlayTools.duplicate(p.id, collection: ui.overlayCollection, in: &$0) }
                open(copy)
            }
            CollectionMembership(path: \.propCollections, itemID: p.id)
            Divider()
            Button("Delete overlay", role: .destructive) {
                // Stay on a neighboring overlay rather than blanking the editor.
                let next = Self.neighbor(of: p.id, in: listed)
                OverlayTools.delete(p.id)
                if on { open(next) }
            }
        }
        .help(p.name)
    }

    // MARK: The overlay

    @ViewBuilder private var stage: some View {
        if let p = current {
            let s = Self.slide(p)
            VStack(spacing: 0) {
                CanvasToolbar(slide: s, selection: $selection, snapping: $snapping, guides: $guides,
                              canUndo: !undoStack.isEmpty, canRedo: !redoStack.isEmpty, undo: undo, redo: redo, previewBuild: nil)
                    .id(p.id)       // Edit > Duplicate is handed this overlay's when it appears
                    .padding(.horizontal, 12).padding(.vertical, 8)
                Hairline()
                FormatBar(slide: s, presentation: .constant(Presentation(name: p.name)), selection: $selection, theme: store.defaultTheme, sharesLook: false)
                Hairline()
                SlideCanvasEditor(slide: s, theme: store.defaultTheme, selection: $selection, previewStart: previewStart, snapping: snapping, guides: guides,
                                  onEditMedia: { editingMedia = $0.map(MediaPick.init) })
                    .background(Color.black)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Signal.surfaceSunken)
                    .contentShape(Rectangle())
                    // Beside the overlay is close enough: it lands in the middle.
                    .dropDestination(for: SlideCommand.self) { items, _ in
                        let ids = SlideCanvasEditor.place(items, at: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2), in: &s.wrappedValue)
                        guard !ids.isEmpty else { return false }
                        selection = Set(ids)
                        store.addToMediaBin(items.compactMap(\.media))
                        return true
                    }
            }
        } else {
            Text(store.show.props.isEmpty ? "Press Add on the left to make an overlay." : "Choose an overlay on the left.")
                .foregroundStyle(Brand.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Tabs

    private var tabs: some View {
        VStack(spacing: 0) {
            IconTabs(items: Tab.allCases.map { ($0, $0.title, $0.icon) }, selection: $tab)
                .background(Signal.surfaceHeader)
            if tab == .media {
                EditorMediaTab(slide: nil) { e in
                    guard let p = current else { return }
                    Self.slide(p).wrappedValue.elements.append(e)
                    selection = [e.id]
                }
            } else {
                ScrollView {
                    Group {
                        if let p = current {
                            if tab == .object { objectTab(p) } else { overlayTab(Self.binding(p)) }
                        } else {
                            hint("Choose an overlay on the left.")
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .id(tab)        // each tab starts at its top
            }
        }
        .font(Signal.sans(12))
        .background(Signal.surface)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(Signal.bodySm).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func objectTab(_ p: Prop) -> some View {
        let s = Self.slide(p)
        if let e = EditorTabs.shown(s.wrappedValue, selection) {
            let element = EditorTabs.element(e, in: s)
            VStack(alignment: .leading, spacing: 14) {
                ObjectInspector(element: element, theme: store.defaultTheme,
                                onDelete: { s.wrappedValue.elements.removeAll { $0.id == e.id }; selection.remove(e.id) },
                                onEditMedia: { editingMedia = MediaPick(id: e.id) }, previewBuild: { previewStart = Date() }, part: .object)
                if e.kind == .text { ElementBuildCard(element: element, theme: store.defaultTheme, preview: { previewStart = Date() }) }
            }
            .id(e.id)
        } else if selection.count > 1 {
            hint("\(selection.count) objects picked. Drag them together, or use Align and Arrange above the overlay.")
        } else {
            hint(p.elements.isEmpty ? "Nothing on this overlay yet. Drop a picture or video on it, or add text, a shape or media above it."
                                    : "Click something on the overlay to change it.")
        }
    }

    private func overlayTab(_ p: Binding<Prop>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Name", text: p.name).textFieldStyle(.roundedBorder)
            HStack {
                Toggle("Clears itself after", isOn: Binding(get: { p.wrappedValue.autoClear != nil }, set: { p.wrappedValue.autoClear = $0 ? 15 : nil }))
                    .toggleStyle(.checkbox)
                if p.wrappedValue.autoClear != nil {
                    TextField("", value: Binding(get: { p.wrappedValue.autoClear ?? 15 }, set: { p.wrappedValue.autoClear = max(1, $0) }), format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 52)
                    Text("seconds")
                }
            }
            .help("Takes the overlay off the screens by itself")
            Hairline()
            VStack(alignment: .leading, spacing: 6) {
                Caps("Screens, for every overlay")
                OverlayScreensMenu()
            }
        }
    }
}
