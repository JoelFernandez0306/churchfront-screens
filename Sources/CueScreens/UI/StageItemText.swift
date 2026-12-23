import SwiftUI

extension StageItem {
    /// Draws words of its own, so it has a font and a place for them; a slide's picture or a screen doesn't.
    var hasText: Bool { ![.currentSlide, .nextSlide, .screen].contains(kind) }
}

/// The nine places an item's words can sit inside its box.
struct TextSpot: Hashable, Identifiable {
    var down: VAlign
    var across: HAlign
    var id: Self { self }

    static let rows: [[TextSpot]] = VAlign.allCases.map { v in HAlign.allCases.map { TextSpot(down: v, across: $0) } }

    init(down: VAlign, across: HAlign) { self.down = down; self.across = across }

    /// Where an item's words sit now, its kind's usual place when it hasn't been given one.
    init(of item: StageItem) { self.init(down: item.shownVAlign, across: item.shownHAlign) }

    func apply(to item: inout StageItem) { item.vAlign = down; item.hAlign = across }

    var title: String {
        let side = switch across { case .leading: "left"; case .center: "center"; case .trailing: "right" }
        switch down {
        case .top: return "Top " + side
        case .middle: return across == .center ? "Center" : "Middle " + side
        case .bottom: return "Bottom " + side
        }
    }
}

/// The choices the stage editor's side panel and right-click menu share.
@MainActor
enum StageTextChoices {
    static let weights = [300, 400, 500, 600, 700, 800, 900]
    static let sizes = [36, 48, 60, 72, 84, 96, 110, 130, 150, 180, 220]
    static let colors: [(name: String, color: RGBA)] = [
        ("White", .white), ("Light blue", .refresh), ("Grey", RGBA(r: 0.6, g: 0.6, b: 0.6)),
        ("Yellow", RGBA(r: 1, g: 0.85, b: 0.2)), ("Orange", RGBA(r: 1, g: 0.6, b: 0.2)),
        ("Green", RGBA(r: 0.4, g: 0.9, b: 0.45)), ("Red", RGBA(r: 1, g: 0.35, b: 0.35)),
    ]

    /// This Mac's fonts, with the item's own even when it isn't installed here (a layout made on another Mac).
    static func fonts(including current: String) -> [String] {
        Set(TextStyleEditor.families + [StageItem.usualFont, current]).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

/// Font, size, color and place of a stage item's words, for the panel beside the canvas.
struct StageTextInspector: View {
    @Binding var item: StageItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caps("Text")
            Picker("Font", selection: Binding(get: { item.shownFont }, set: { item.font = $0 })) {
                ForEach(StageTextChoices.fonts(including: item.shownFont), id: \.self) { Text($0).tag($0) }
            }
            Picker("Weight", selection: Binding(get: { item.shownWeight }, set: { item.weight = $0 })) {
                ForEach(Set(StageTextChoices.weights + [item.shownWeight]).sorted(), id: \.self) { Text(ThemeTextInspector.weightName($0)).tag($0) }
            }
            HStack {
                Text("Text size")
                TextField("", value: $item.size, format: .number).frame(width: 56)
                Stepper("", value: $item.size, in: 10...400, step: 4).labelsHidden()
                ColorPicker("", selection: Binding(get: { item.color.color }, set: { item.color = RGBA($0) })).labelsHidden()
                    .help("Text color")
            }
            Toggle("All caps", isOn: Binding(get: { item.uppercase == true }, set: { item.uppercase = $0 })).toggleStyle(.checkbox)
            Text("Where the words sit in the box")
            TextSpotGrid(item: $item)
        }
    }
}

/// A small picture of the box: click one of its nine places to put the words there.
struct TextSpotGrid: View {
    @Binding var item: StageItem

    var body: some View {
        VStack(spacing: 3) {
            ForEach(TextSpot.rows, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(row) { spot in
                        let on = TextSpot(of: item) == spot
                        Button { spot.apply(to: &item) } label: {
                            Image(systemName: icon(spot.across))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(on ? Signal.accent : Signal.inkMuted)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(spot))
                                .padding(5)
                                .frame(width: 52, height: 30)
                                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(on ? Signal.accentSoft : Signal.surfaceRaised))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(spot.title)
                        .accessibilityLabel(spot.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .padding(4)
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong))
    }

    private func icon(_ h: HAlign) -> String {
        switch h { case .leading: "text.alignleft"; case .center: "text.aligncenter"; case .trailing: "text.alignright" }
    }

    private func alignment(_ s: TextSpot) -> Alignment {
        Alignment(horizontal: s.across.horizontal, vertical: s.down.vertical)
    }
}

/// The text part of a stage item's right-click menu.
struct StageTextMenu: View {
    var item: StageItem
    /// Changes the item, wherever it is in the layout by then.
    var edit: (@escaping (inout StageItem) -> Void) -> Void

    var body: some View {
        Menu("Text position") {
            ForEach(TextSpot.rows, id: \.self) { row in
                Section {
                    ForEach(row) { spot in
                        choice(spot.title, on: TextSpot(of: item) == spot) { spot.apply(to: &$0) }
                    }
                }
            }
        }
        Menu("Font") {
            ForEach(StageTextChoices.fonts(including: item.shownFont), id: \.self) { f in
                choice(f, on: item.shownFont == f) { $0.font = f }
            }
        }
        Menu("Weight") {
            ForEach(StageTextChoices.weights, id: \.self) { w in
                choice(ThemeTextInspector.weightName(w), on: item.shownWeight == w) { $0.weight = w }
            }
        }
        Menu("Text size") {
            Button("Bigger") { edit { $0.size = min(400, $0.size + 4) } }
            Button("Smaller") { edit { $0.size = max(10, $0.size - 4) } }
            Divider()
            ForEach(StageTextChoices.sizes, id: \.self) { n in
                choice("\(n)", on: item.size == Double(n)) { $0.size = Double(n) }
            }
        }
        Menu("Text color") {
            ForEach(StageTextChoices.colors, id: \.name) { c in
                choice(c.name, on: item.color == c.color) { $0.color = c.color }
            }
        }
        choice("All caps", on: item.uppercase == true) { $0.uppercase = !($0.uppercase ?? false) }
    }

    /// A menu line with a check mark when it is the one in use.
    private func choice(_ title: String, on: Bool, _ change: @escaping (inout StageItem) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: { _ in edit(change) }))
    }
}
