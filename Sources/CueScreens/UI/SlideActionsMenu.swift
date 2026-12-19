import SwiftUI

/// "Actions" in a slide's right-click menu: what the slide does when it goes live, each one removable,
/// and the common ones to add without opening the editor (macros, looks, stage layouts, overlays, timers,
/// music and clears).
struct SlideActionsMenu: View {
    var slide: Slide
    var edit: ((inout Slide) -> Void) -> Void
    var store = Store.shared

    var body: some View {
        let s = store.show
        Menu(slide.actions.isEmpty ? "Actions" : "Actions (\(slide.actions.count))") {
            if !slide.actions.isEmpty {
                Section("When this slide goes live") {
                    ForEach(Array(slide.actions.enumerated()), id: \.offset) { i, a in
                        Button("Remove \(a.named)") { edit { if $0.actions.indices.contains(i) { $0.actions.remove(at: i) } } }
                    }
                }
                Button("Remove all actions") { edit { $0.actions = [] } }
                Divider()
            }
            pick("Run macro", s.macros) { .macro($0.id) } name: { $0.name }
            pick("Change look", s.looks) { .setLook($0.id) } name: { $0.name }
            pick("Stage layout", s.stageLayouts) { .setStageLayout(screen: nil, layout: $0.id) } name: { $0.name }
            pick("Overlay on or off", s.props) { .toggleProp($0.id) } name: { $0.name }
            pick("Start timer", s.timers) { .startTimer($0.id) } name: { $0.name }
            pick("Play music", s.audioPlaylists) { .playAudioPlaylist($0.id) } name: { $0.name }
            Menu("Clear") {
                add(.clearAll)
                ForEach(Layer.allCases) { add(.clear($0)) }
                add(.clearToLogo)
                add(.hideMessage)
                add(.stopAudio)
            }
        }
        .help("What this slide does when it goes live. Remove one, or add a macro, look, stage layout, overlay, timer, music or clear.")
    }

    /// A submenu of things of one kind; the ones already on the slide are checked and do nothing again.
    @ViewBuilder private func pick<T: Identifiable>(_ title: String, _ items: [T], _ action: @escaping (T) -> Action,
                                                     name: @escaping (T) -> String) -> some View {
        if !items.isEmpty {
            Menu(title) {
                ForEach(items) { t in
                    let a = action(t)
                    let on = slide.actions.contains(a)
                    Button { if !on { edit { $0.actions.append(a) } } } label: {
                        if on { Label(name(t), systemImage: "checkmark") } else { Text(name(t)) }
                    }
                }
            }
        }
    }

    private func add(_ a: Action) -> some View {
        let on = slide.actions.contains(a)
        return Button { if !on { edit { $0.actions.append(a) } } } label: {
            if on { Label(a.named, systemImage: "checkmark") } else { Text(a.named) }
        }
    }
}
