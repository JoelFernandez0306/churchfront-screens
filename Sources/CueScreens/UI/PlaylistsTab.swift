import AppKit
import SwiftUI

/// The sidebar's tabs. In Edit there are five, which only fit one row on a wide sidebar; on a narrow one Looks and
/// Canvases drop to a second row, so every name stays whole.
struct SidebarTabs: View {
    @Binding var selection: UIState.SidebarMode

    var body: some View {
        let tabs = UIState.SidebarMode.visible
        let build = tabs.filter { !$0.showsSlides }
        ViewThatFits(in: .horizontal) {
            row(tabs)
            VStack(spacing: 0) {
                row(tabs.filter(\.showsSlides))
                if !build.isEmpty { row(build) }
            }
        }
        .padding(.top, 4)
        .background(Signal.surfaceHeader)
    }

    private func row(_ tabs: [UIState.SidebarMode]) -> some View {
        Segments(items: tabs.map { ($0, $0.rawValue) }, selection: $selection, spacing: 16, size: 11)
            .padding(.horizontal, 16)
    }
}

/// Every playlist, in the order the operator likes. Drag one, or click it and press the Up and Down arrows, to move
/// it; double-click to run it in Service; right-click for the rest, Planning Center's songs among it.
struct PlaylistsTab<Menu: View>: View {
    var run: (UUID) -> Void
    var export: (Set<LibraryPick>) -> Void
    var delete: (Set<LibraryPick>) -> Void
    @ViewBuilder var menu: (Set<LibraryPick>) -> Menu
    var store = Store.shared
    var ui = UIState.shared
    var live = Live.shared
    var arrows = PlaylistArrows.shared
    @State private var search = ""
    @State private var picks: Set<LibraryPick> = []

    private var query: String { search.trimmingCharacters(in: .whitespaces) }
    private var listed: [Playlist] {
        let all = store.orderedPlaylists
        return query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Brand.dim)
                TextField("Search playlists", text: $search).textFieldStyle(.plain)
                    .onExitCommand { search = "" }
            }
            .font(Signal.body)
            .padding(.horizontal, 12).frame(height: Signal.controlMD)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong))
            .padding(16)

            ScrollViewReader { proxy in
                List(selection: $picks) {
                    ForEach(listed) { pl in
                        row(pl).tag(LibraryPick.playlist(pl.id)).id(pl.id)
                    }
                    // Only the whole list can be reordered: a search shows playlists that aren't next to each other.
                    .onMove(perform: query.isEmpty && ui.gate(.editLibrary) == .open ? { store.movePlaylists(from: $0, to: $1) } : nil)
                    if listed.isEmpty {
                        Text(query.isEmpty ? "No playlists yet. Press + to make one." : "No matches for \"\(query)\"")
                            .font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).padding(.vertical, 8)
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .contextMenu(forSelectionType: LibraryPick.self) { menu($0) } primaryAction: { items in
                    if items.count == 1, case .playlist(let id) = items.first { run(id) }
                }
                .onDeleteCommand { if !picks.isEmpty { delete(picks) } }
                .background(PlaylistArrows.Area())
                .onChange(of: arrows.moves) { if let id = arrows.picked { proxy.scrollTo(id) } }
            }
            .showGate(.editLibrary, disables: false)

            HStack {
                Button { NewItems.playlist() } label: { Image(systemName: "plus") }
                    .help("New playlist")
                Button { export(picks) } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(picks.isEmpty)
                    .help("Export the selected playlists, with their songs and media, to open in Innovation Screens on another Mac")
                Spacer()
                Text(arrows.ready ? "Up and Down move it" : "\(store.show.playlists.count)")
                    .font(Brand.font(11)).foregroundStyle(Brand.dim)
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
        .onChange(of: picks, initial: true) { tellArrows() }
        .onChange(of: query) { tellArrows() }
        .onChange(of: store.show.playlists.count) {
            picks = picks.filter { if case .playlist(let id) = $0 { store.playlist(id) != nil } else { false } }
        }
        .onDisappear { arrows.picked = nil }
    }

    /// The arrow keys move one playlist, in the whole list.
    private func tellArrows() {
        if query.isEmpty, picks.count == 1, case .playlist(let id) = picks.first { arrows.picked = id } else { arrows.picked = nil }
    }

    private func row(_ pl: Playlist) -> some View {
        let running = ui.playlistID == pl.id
        let number = store.playlistNumber(pl.id) ?? 0
        return HStack(spacing: 8) {
            Circle().fill(live.slide?.playlistID == pl.id ? Signal.program : .clear).frame(width: 6, height: 6)
            Image(systemName: "list.bullet.rectangle").font(.system(size: 11)).foregroundStyle(running ? Signal.accent : Signal.inkSubtle)
            Text(pl.name).font(Brand.font(13, running ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(running ? Signal.accent : Signal.ink)
            Spacer(minLength: 4)
            if arrows.ready, arrows.picked == pl.id {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 10)).foregroundStyle(Signal.inkMuted)
            }
            if let d = pl.date { Text(d, format: .dateTime.month(.abbreviated).day()).font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle) }
            Text("\(pl.items.filter { !$0.isHeader }.count)").font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
        }
        .help((running ? "Open in Service." : "Double-click to open in Service.")
              + " Playlist \(number) for MIDI and remote control, wherever it is in this list: the newest is always 1.")
    }
}

/// The Up and Down keys in the Playlists tab. They normally change slides, so they move a playlist only right after
/// it was clicked: a click anywhere else, or any other slide key, gives them back to the slides.
@MainActor
@Observable
final class PlaylistArrows {
    static let shared = PlaylistArrows()
    /// The one playlist selected in the tab.
    var picked: UUID?
    /// Bumped after a move by key, so the list can scroll to the playlist.
    private(set) var moves = 0
    /// The last click was in the list.
    private(set) var clicked = false
    /// Behind each showing of the list: the layouts of Show and Edit have one each, and they overlap while the mode changes.
    @ObservationIgnored private let areas = NSHashTable<NSView>.weakObjects()
    @ObservationIgnored private var monitor: Any?

    var ready: Bool { clicked && picked != nil && UIState.shared.gate(.editLibrary) == .open }

    func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { PlaylistArrows.shared.mouseDown(event) }
            return event
        }
    }

    func mouseDown(_ e: NSEvent) {
        let inside = showing(in: e.window).contains { $0.bounds.contains($0.convert(e.locationInWindow, from: nil)) }
        if clicked != inside { clicked = inside }
    }

    private func showing(in window: NSWindow?) -> [NSView] {
        window == nil ? [] : areas.allObjects.filter { $0.window === window }
    }

    /// True when the key was for a playlist. At the top or bottom it still is, so holding the key never runs on into the slides.
    func handle(_ e: NSEvent) -> Bool {
        let up = e.keyCode == 126, down = e.keyCode == 125
        guard up || down, e.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty else {
            if clicked { clicked = false }
            return false
        }
        guard ready, let id = picked, !showing(in: e.window).isEmpty else { return false }
        if Store.shared.stepPlaylist(id, by: up ? -1 : 1) { moves += 1 }
        return true
    }

    /// Behind the list, to know where it is.
    struct Area: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView {
            let v = NSView()
            PlaylistArrows.shared.areas.add(v)
            return v
        }
        func updateNSView(_ v: NSView, context: Context) {}
    }
}
