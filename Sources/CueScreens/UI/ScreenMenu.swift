import SwiftUI

/// What a right-click on a screen's picture offers, wherever the outputs are shown: edit how the screen looks
/// in the live look, open its settings, add another screen like it (two side screens that show the same thing),
/// and move it in the screen order.
@MainActor
enum ScreenMenu {
    @ViewBuilder static func items(_ id: UUID) -> some View {
        let name = Store.shared.show.screens.first { $0.id == id }?.name ?? "this screen"
        Button("Edit how \(name) looks…") { editLook(id) }
        Button("Screen settings…") { openSetup() }
        Divider()
        Button("Add a screen like \(name)") { if duplicate(id) != nil { openSetup() } }
        Button("Add a new screen") { addScreen(); openSetup() }
        Divider()
        ScreenOrder.menu(id)
    }

    /// Opens the live look in the Looks window, scrolled to this screen's card.
    static func editLook(_ id: UUID) {
        DesignWindow.shared.focusScreen = id
        DesignWindow.open(.look(Store.shared.currentLook.id))
    }

    static func openSetup() { DesignWindow.shared.opener?(id: "screens") }

    /// A new presentation screen, off until its output is picked in Screen Setup.
    @discardableResult static func addScreen() -> UUID {
        var sc = ScreenConfig(name: "Screen \(Store.shared.show.screens.count + 1)", role: .audience)
        sc.output = .none
        Store.shared.editShow { $0.screens.append(sc) }
        return sc.id
    }

    /// A copy of a screen placed right after it, with the same settings in every look, so it shows the same thing.
    /// Its output starts off: two screens can't drive the same display, so the operator picks the copy's own.
    @discardableResult static func duplicate(_ id: UUID) -> UUID? {
        guard let i = Store.shared.show.screens.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = Store.shared.show.screens[i]
        copy.id = UUID()
        copy.output = .none
        copy.name = copyName(copy.name, taken: Set(Store.shared.show.screens.map(\.name)))
        Store.shared.editShow { s in
            s.screens.insert(copy, at: min(i + 1, s.screens.count))
            for l in s.looks.indices {
                if let sl = s.looks[l].screens[id] { s.looks[l].screens[copy.id] = sl }
            }
        }
        return copy.id
    }

    /// "Side" becomes "Side 2"; "Side 2" becomes "Side 3", skipping names already in use.
    static func copyName(_ name: String, taken: Set<String>) -> String {
        var base = name
        var n = 2
        if let last = name.split(separator: " ").last, let k = Int(last), name.contains(" ") {
            base = String(name.dropLast(last.count + 1)); n = k + 1
        }
        while taken.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
}

/// The plus in the Outputs header: a new screen, or another like one that exists.
struct AddScreenMenu: View {
    var store = Store.shared
    var body: some View {
        Menu {
            Button("New screen") { ScreenMenu.addScreen(); ScreenMenu.openSetup() }
            let audience = store.show.screens.filter { $0.enabled && $0.role == .audience }
            if !audience.isEmpty {
                Section("Same as") {
                    ForEach(audience) { s in Button(s.name) { if ScreenMenu.duplicate(s.id) != nil { ScreenMenu.openSetup() } } }
                }
            }
        } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Signal.inkMuted)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Add a screen. Same as copies a screen and its looks, for side screens that show the same thing.")
    }
}
