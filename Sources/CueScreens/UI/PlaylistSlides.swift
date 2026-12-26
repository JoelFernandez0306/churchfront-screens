import SwiftUI

/// A playlist's slides in one scroll, item after item, as a run sheet:
/// scroll down through the whole service instead of picking each item to see
/// its slides. Headers sit between the presentations; placeholders are left out.
/// Picking an item in the sidebar or the service timeline scrolls to it, and
/// the view follows the live slide.
struct PlaylistSlides: View {
    var playlistID: UUID
    @Bindable var ui = UIState.shared
    var store = Store.shared
    var live = Live.shared
    @State private var width: CGFloat?
    @State private var rows = PlaylistRows()

    var body: some View {
        if let pl = store.playlist(playlistID) {
            ScrollViewReader { proxy in
                ScrollView {
                    // Not lazy: a lazy stack guesses the height of songs it hasn't drawn. After a jump to a
                    // section those guesses left it lost: it bounced off an edge that wasn't there and wouldn't
                    // scroll. Each song's grid is lazy, so only the slides near the view are drawn either way.
                    VStack(alignment: .leading, spacing: 0) {
                        // Placeholders stay in the sidebar and timeline, where they're
                        // filled; here they'd only be empty space.
                        ForEach(Array(pl.items.enumerated()).filter { !$0.element.isPlaceholder }, id: \.element.id) { i, item in
                            row(pl, i, item).id(item.id).background { PlaylistRowAnchor(id: item.id, rows: rows) }
                        }
                        if pl.items.isEmpty {
                            Text("This playlist is empty. Drag presentations onto it from the Library.")
                                .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle).padding(24)
                        }
                    }
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { HandScrollWatch(playlistID: pl.id) }
                    .background {
                        GeometryReader { g in
                            Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
                        }
                    }
                }
                .onAppear {
                    // Opening the playlist, or back from the editor: the item just picked
                    // (a click that closed the editor used to land on the live slide
                    // instead), else the live slide when it's in this playlist, else where
                    // the operator was.
                    if let id = ui.playlistScroll, pl.items.contains(where: { $0.id == id }) { settle(id) }
                    else if LiveFollow.away, let p = LiveFollow.place, p.playlist == pl.id { goBack(pl, to: p.y) }
                    else if let c = liveCell(pl) { toCell(proxy, c) }
                    else if let i = ui.itemIndex, pl.items.indices.contains(i) { settle(pl.items[i].id) }
                    ui.playlistScroll = nil
                }
                .onChange(of: ui.playlistScrollTick) { _, _ in
                    guard let id = ui.playlistScroll else { return }
                    settle(id)
                    ui.playlistScroll = nil
                }
                .onChange(of: FollowState.shared.returns) { _, _ in if let c = liveCell(pl) { toCell(proxy, c) } }
                .onChange(of: live.slide) { _, _ in
                    // Stepping through a song moves the view only when the live slide
                    // leaves it; a jump to a section not yet drawn goes there first.
                    // Only for the slide that is still live. Fast Next presses left these
                    // checks a step behind: the anchor had handled the newer slide, so the stale
                    // one jumped the view back to the top of the song (first Sunday).
                    guard let cue = live.slide, liveCell(pl) != nil, LiveFollow.follows(cue) else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        guard live.slide == cue, let c = liveCell(pl), LiveFollow.handled != cue || !inView(c) else { return }
                        toCell(proxy, c)
                    }
                }
            }
        }
    }

    /// The live slide, when it went live from this playlist: its item's row
    /// and its own cell inside that row.
    private func liveCell(_ pl: Playlist) -> (row: UUID, cell: String, at: Int, of: Int)? {
        guard let cue = live.slide, cue.playlistID == pl.id, let i = cue.itemIndex, pl.items.indices.contains(i),
              let p = store.presentation(cue.presentationID) else { return nil }
        let order = p.ordered()
        return order.indices.contains(cue.index) ? (pl.items[i].id, "\(i)-\(order[cue.index].id)", cue.index, order.count) : nil
    }

    /// A slide's cell only exists once its section is drawn, so go to the
    /// section first, then to the slide.
    private func toCell(_ proxy: ScrollViewProxy, _ c: (row: UUID, cell: String, at: Int, of: Int)) {
        let cue = live.slide, scrolls = LiveFollow.handScrolls
        LiveFollow.away = false
        if let (sv, y) = middle(c) { PlaylistRows.scroll(sv, to: y - sv.contentView.bounds.height / 2, animated: false) }
        else { proxy.scrollTo(c.row, anchor: .top) }
        // Once the section is drawn, center the slide; a second pass only if
        // the first landed short (rows above settled their heights). Both skip
        // once another slide has gone live, which follows itself.
        for delay in [0.1, 0.35] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard live.slide == cue, LiveFollow.handScrolls == scrolls else { return }
                if let (sv, y) = middle(c) { PlaylistRows.scroll(sv, to: y - sv.contentView.bounds.height / 2, animated: false) }
                else { proxy.scrollTo(c.cell, anchor: .center) }
            }
        }
    }

    /// The middle of a slide in the scroll view, worked out from its place in the song, drawn or not.
    /// Nil when the song keeps its natural height (a slide with a play bar).
    private func middle(_ c: (row: UUID, cell: String, at: Int, of: Int)) -> (NSScrollView, CGFloat)? {
        if let s = live.currentSlide?.slide, SlideVideoBar.applies(to: s) { return nil }
        guard let (sv, row) = rows.frame(c.row), let width,
              let size = SlideGridSize(width: width - 28, minimum: ui.thumbSize, count: c.of) else { return nil }
        let top = row.maxY - 14 - size.total + CGFloat(c.at / size.columns) * (size.cell + SlideGridSize.down)
        return (sv, top + size.cell / 2)
    }

    /// Whether a slide's middle is on screen. A slide whose place can't be worked out counts as there.
    private func inView(_ c: (row: UUID, cell: String, at: Int, of: Int)) -> Bool {
        guard let (sv, y) = middle(c) else { return true }
        return sv.contentView.bounds.minY < y && y < sv.contentView.bounds.maxY
    }

    /// Puts an item at the top of the view. It checks again once new rows have settled their
    /// heights, unless the operator has started scrolling by then.
    private func settle(_ id: UUID) {
        // Somewhere other than the live song counts as going elsewhere: slides changing by themselves leave it alone.
        if let pl = store.playlist(playlistID), let c = liveCell(pl) { LiveFollow.away = c.row != id } else { LiveFollow.away = false }
        let scrolls = LiveFollow.handScrolls
        if let (sv, row) = rows.frame(id) { PlaylistRows.scroll(sv, to: row.minY, animated: true) }
        for delay in [0.25, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard LiveFollow.handScrolls == scrolls, let (sv, row) = rows.frame(id) else { return }
                PlaylistRows.scroll(sv, to: row.minY, animated: false)
                LiveFollow.place = (playlistID, sv.contentView.bounds.minY)
            }
        }
    }

    /// Puts the view back where the operator left it, after the editor.
    private func goBack(_ pl: Playlist, to y: CGFloat) {
        let scrolls = LiveFollow.handScrolls
        for delay in [0, 0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard LiveFollow.away, LiveFollow.handScrolls == scrolls else { return }
                for item in pl.items {
                    guard let (sv, _) = rows.frame(item.id) else { continue }
                    PlaylistRows.scroll(sv, to: y, animated: false)
                    return
                }
            }
        }
    }

    @ViewBuilder private func row(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) -> some View {
        switch item.kind {
        case .presentation(let pid):
            SlideGrid(presentationID: pid, playlistID: pl.id, item: i, width: width)
        case .header(let name):
            Text(name).font(Signal.sans(13, .bold))
                .foregroundStyle(item.color?.textOn ?? Signal.inkMuted)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(item.color?.color ?? Signal.surfaceHeader)
        case .placeholder:
            EmptyView()
        case .media(let m):
            HStack(spacing: 8) {
                Image(systemName: m.kind == .audio ? "waveform" : "film").foregroundStyle(Signal.inkMuted)
                Text(m.name).font(Signal.sans(13, .semibold))
                Spacer()
                PillButton(title: "Play", quiet: true, height: 24) { live.perform(.playMedia(m)) }
            }
            .padding(.horizontal, 14).frame(minHeight: 40)
            .overlay(alignment: .bottom) { Hairline() }
        }
    }
}

extension PlaylistItem {
    var isPlaceholder: Bool { if case .placeholder = kind { return true } else { return false } }
    var isHeader: Bool { if case .header = kind { return true } else { return false } }
}
