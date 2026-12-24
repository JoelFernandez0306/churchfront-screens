import SwiftUI
import AppKit

/// Show mode's right side. During a service the operator cues from the playlist and watches what
/// goes out, so the whole column is a multiview: every screen stacked full width in the screen order,
/// each at its own shape, with a red edge while it is on air. The output meter runs across under the screens,
/// then one section with two tabs, Overlays (first) and Macros. It folds away from its header; number keys fire
/// the macros either way. Right-click a screen to edit how it looks, or to add another like it.
struct ShowMultiview: View {
    var store = Store.shared
    var live = Live.shared
    var deck = AudioDeck.shared
    /// Screens left out of the multiview, by id.
    @AppStorage("multiviewHidden") private var hiddenRaw = ""
    enum Tab { case overlays, macros }
    /// Overlays each time Show mode opens.
    @State private var tab: Tab
    /// Open unless the operator folds it. A new key, so a section folded before the tabs starts open.
    @AppStorage("outputsTabsOpen") private var drawerOpen = true
    @AppStorage("mixerOpen") private var mixerOpen = false
    /// Classic scroll bars (a mouse plugged in) take width; overlay ones don't (as in the Outputs grid).
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle
    private var scrollerGutter: CGFloat {
        scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    init(tab: Tab = .overlays) { _tab = State(initialValue: tab) }

    /// The tab that shows: Macros when Customize Show mode hides the overlays.
    private var openTab: Tab { Self.shownTab(tab, overlays: UIState.shared.shows(.overlays)) }
    nonisolated static func shownTab(_ picked: Tab, overlays: Bool) -> Tab { overlays ? picked : .macros }

    private var hidden: Set<String> { Set(hiddenRaw.split(separator: ",").map(String.init)) }
    private var screens: [ScreenConfig] { store.show.screens.filter(\.enabled) }
    private var shown: [ScreenConfig] { screens.filter { !hidden.contains($0.id.uuidString) } }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                PanelHeader(title: "Outputs", trailing: AnyView(HStack(spacing: 10) { AddScreenMenu(); screenPicker }))
                // The tiles' width is fixed from the space outside the scroll view, with room kept for a
                // classic scroll bar. Letting the bar narrow the tiles made them shorter, which hid the bar,
                // which made them taller again: a layout loop AppKit aborts on (every launch crashed
                // once the stacked screens were about as tall as the panel).
                GeometryReader { inner in
                    ScrollView {
                        VStack(spacing: 14) {
                            ForEach(shown) { s in tile(s) }
                            if shown.isEmpty {
                                Text("Every screen is hidden. Pick screens from the menu above.")
                                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).padding(.top, 20)
                            }
                        }
                        .padding(.leading, 14).padding(.trailing, max(4, 14 - scrollerGutter)).padding(.vertical, 12)
                        .frame(width: max(0, inner.size.width - scrollerGutter))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
                    scrollerStyle = NSScroller.preferredScrollerStyle
                }
                PlayheadStrip()     // what is timed on the outputs, just above the meter
                Hairline()
                meterBar
                if mixerOpen { Hairline(); MixerPanel() }
                Hairline()
                drawerHeader
                if drawerOpen {
                    let height = max(220, geo.size.height * 0.45)
                    switch openTab {
                    case .macros: OperatorPanel().frame(height: height)
                    case .overlays:
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) { PropsTool() }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 16)
                        }
                        .frame(height: height)
                        .showGate(.overlays)
                    }
                }
            }
        }
        .background(Brand.panel)
    }

    // MARK: Screens

    private func tile(_ s: ScreenConfig) -> some View {
        let onAir = showsSomething(s)
        return VStack(alignment: .leading, spacing: 5) {
            ScreenComposite(screenID: s.id)
                .aspectRatio(CGFloat(s.width) / CGFloat(max(1, s.height)), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(onAir ? Signal.program : Brand.line, lineWidth: onAir ? 2 : 1))
                .overlay(alignment: .topLeading) {
                    if onAir {
                        Text("LIVE").font(Signal.sans(9, .bold)).tracking(0.6).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Signal.program))
                            .padding(5)
                    }
                }
            HStack(spacing: 5) {
                Circle().fill(s.output == .none || !live.showScreens ? Signal.inkSubtle : Signal.success).frame(width: 6, height: 6)
                Text(s.name).font(Signal.sans(12, .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(outputName(s)).font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle).lineLimit(1)
            }
        }
        .contextMenu {
            ScreenMenu.items(s.id)
            Divider()
            Button("Hide from the multiview") { toggle(s) }
        }
    }

    /// LIVE only when this screen is putting something out: one of the layers its look shows has
    /// something up (a lower-third look ignores an empty slide), or for a stage screen, a slide is live.
    private func showsSomething(_ s: ScreenConfig) -> Bool {
        guard live.showScreens, s.output != .none else { return false }
        if CameraCues.shared.cue(on: s.id) != nil { return true }
        if s.role == .stage { return live.currentSlide != nil }
        let look = store.liveLook(for: s.id)
        let l = look.layers
        if l.contains(.media) {
            if live.media != nil || (live.logo && store.show.logo != nil) { return true }
            if let c = store.mediaCanvas(forScreen: s.id), live.canvasMedia[c.id] != nil { return true }
        }
        if l.contains(.slide), let ps = live.currentSlide {
            let lowerThird = look.themeID != nil || look.lowerThirdID != nil
            if !lowerThird || !ps.slide.flattened.elements.isEmpty { return true }
        }
        if l.contains(.announcements), live.announcement != nil { return true }
        if l.contains(.props), !live.props.isEmpty { return true }
        if l.contains(.messages), live.message != nil { return true }
        return false
    }

    private var screenPicker: some View {
        Menu {
            Section("Show in the multiview") {
                ForEach(screens) { s in
                    Toggle(s.name, isOn: Binding(get: { !hidden.contains(s.id.uuidString) }, set: { _ in toggle(s) }))
                }
            }
            Divider()
            Button("Show every screen") { hiddenRaw = "" }
        } label: {
            Image(systemName: "rectangle.stack").font(.system(size: 11, weight: .semibold)).foregroundStyle(Signal.inkMuted)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Which screens show here. Their order follows the screen order (drag them in the all-screens view or use a screen's menu).")
    }

    private func toggle(_ s: ScreenConfig) {
        var h = hidden
        let id = s.id.uuidString
        if h.contains(id) { h.remove(id) } else { h.insert(id) }
        hiddenRaw = h.sorted().joined(separator: ",")
    }

    private func outputName(_ s: ScreenConfig) -> String {
        switch s.output {
        case .none: "off"
        case .window: "window"
        case .display: "display"
        case .decklink(_, _, let key): key ? "fill + key" : "SDI"
        case .decklinkFillKey: "fill + key"
        case .decklinkGroup(let t): "SDI × \(t.count)"
        case .ndi(_, let alpha): alpha ? "NDI + alpha" : "NDI"
        }
    }

    // MARK: Meter and drawer

    private var meterBar: some View {
        // The mixer's segmented stereo meter, on its side.
        let lv: (Float, Float) = deck.mainMuted ? (-80, -80) : deck.levels
        return HStack(spacing: 8) {
            Text("Out").font(Signal.sans(10, .semibold)).foregroundStyle(Signal.inkSubtle)
            HMeter(levels: lv)
                .help("Sound going out, left and right: music, slide audio and videos")
            Button { withAnimation(.easeOut(duration: 0.15)) { mixerOpen.toggle() } } label: {
                Image(systemName: "slider.vertical.3").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mixerOpen ? Signal.accent : Signal.inkMuted).frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(mixerOpen ? "Hide the mixer" : "Show the mixer")
        }
        .padding(.horizontal, 14).frame(height: 34)
        .onAppear { deck.startMeter() }
        .help("Sound going out: music, slide audio and videos")
    }

    /// The tabs across the top of the section, with a chevron that folds it.
    private var drawerHeader: some View {
        HStack(spacing: 4) {
            if UIState.shared.shows(.overlays) {
                tabButton(.overlays, "Overlays", "square.on.square", help: "Overlays: pictures and videos over the screens") {
                    if !live.props.isEmpty {
                        Text("\(live.props.count) on").font(Signal.sans(10, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Signal.program))
                    }
                }
            }
            tabButton(.macros, "Macros", "bolt.fill", help: "Macros. Number keys 1 to 9 fire them whichever tab is open.") {
                Text("1–9").font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Signal.surfaceRaised))
            }
            Button { withAnimation(.easeOut(duration: 0.18)) { drawerOpen.toggle() } } label: {
                Image(systemName: drawerOpen ? "chevron.down" : "chevron.up").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Signal.inkMuted).frame(width: 28, height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(drawerOpen ? "Fold this away to give the screens more room" : "Open the overlays and macros")
        }
        .padding(.horizontal, 6).frame(height: 34)
        .background(Signal.surfaceHeader)
    }

    /// One tab. Clicking it opens the section when it is folded.
    private func tabButton(_ t: Tab, _ title: String, _ icon: String, help: String, @ViewBuilder badge: () -> some View) -> some View {
        let on = drawerOpen && openTab == t
        return Button {
            tab = t
            if !drawerOpen { withAnimation(.easeOut(duration: 0.18)) { drawerOpen = true } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10))
                Text(title).font(Signal.sans(12, .semibold)).lineLimit(1)
                badge()
            }
            .foregroundStyle(on ? Signal.ink : Signal.inkMuted)
            .frame(maxWidth: .infinity).frame(height: 34)
            .overlay(alignment: .bottom) { Rectangle().fill(on ? Signal.accent : .clear).frame(height: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help)
    }
}
