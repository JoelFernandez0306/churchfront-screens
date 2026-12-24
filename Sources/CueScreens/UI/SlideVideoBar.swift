import AVFoundation
import SwiftUI

/// A play bar under the live slide when that slide's video is playing: play or pause, time gone and time left,
/// and a bar to drag to another time. It works the slide's own video, whether it fills the screen (the slide's
/// media) or sits in a box on the slide, so nobody has to go to the outputs to pause it.
struct SlideVideoBar: View {
    var slide: Slide
    var live = Live.shared
    @State private var tick = 0
    @State private var scrub: Double?
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    /// The player of the video this slide put on the screens, with its in and out points.
    struct Playing {
        let player: AVPlayer
        let media: MediaRef
    }

    /// Whether the slide has a video the bar could work.
    static func applies(to slide: Slide) -> Bool {
        slide.media?.kind == .video || slide.elements.contains { $0.kind == .media && $0.media?.kind == .video }
    }

    @MainActor static func playing(_ slide: Slide, live: Live) -> Playing? {
        if let m = slide.media, m.kind == .video, let on = live.media, on.kind == .video, m.showsSame(as: on),
           let slot = MediaDeck.shared.slotIfShowing(on) {
            return Playing(player: slot.player, media: on)
        }
        for e in slide.elements where e.kind == .media {
            if let m = e.media, m.kind == .video, let p = ElementPlayers.shared.existing(m) { return Playing(player: p, media: m) }
        }
        return nil
    }

    /// Time gone and length, within the in and out points.
    static func timing(_ p: AVPlayer, _ m: MediaRef) -> (Double, Double)? {
        guard let full = p.currentItem?.duration.seconds, full.isFinite, full > 0 else { return nil }
        let inP = m.adjust?.inPoint ?? 0
        let d = max(0.01, min(full, m.adjust?.outPoint ?? full) - inP)
        return (max(0, min(d, p.currentTime().seconds - inP)), d)
    }

    var body: some View {
        let _ = tick
        Group {
            if let v = Self.playing(slide, live: live), let td = Self.timing(v.player, v.media) {
                bar(v, td.0, td.1)
            }
        }
        .onReceive(timer) { _ in tick &+= 1 }
    }

    private func bar(_ v: Playing, _ t: Double, _ d: Double) -> some View {
        let paused = v.player.rate == 0
        let f = scrub ?? max(0, min(1, t / d))
        let shown = f * d
        let loops = v.media.endBehavior == .loop
        return HStack(spacing: 6) {
            Button {
                if paused { v.player.rate = Float(v.media.adjust?.speed ?? 1) } else { v.player.pause() }
                Live.shared.log("Slide video: \(paused ? "play" : "pause") \(v.media.name)")
                tick &+= 1
            } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(paused ? Signal.warning : Signal.ink)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Signal.surfaceRaised))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(paused ? "Play the video" : "Pause the video")
            Text(PlayheadStrip.clock(shown)).font(Signal.mono(10)).foregroundStyle(Signal.inkMuted)
            GeometryReader { g in
                let w = max(1, g.size.width)
                ZStack(alignment: .leading) {
                    Capsule().fill(Signal.surfaceRaised).frame(height: 5)
                    Capsule().fill(paused ? Signal.warning : Signal.accent).frame(width: max(5, w * f), height: 5)
                    Circle().fill(Signal.ink).frame(width: 9, height: 9)
                        .offset(x: max(0, min(w - 9, w * f - 4.5)))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let x = max(0, min(1, g.location.x / w))
                        scrub = x
                        seek(v, x * d)
                    }
                    .onEnded { g in
                        seek(v, max(0, min(1, g.location.x / w)) * d)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { scrub = nil }
                    })
            }
            .frame(height: 14)
            .help("Drag to move the video to another time")
            Text("-" + PlayheadStrip.clock(max(0, d - shown))).font(Signal.mono(10))
                .foregroundStyle(!loops && d - shown < 10 ? Signal.warning : Signal.ink)
        }
        .padding(.horizontal, 2)
    }

    private func seek(_ v: Playing, _ seconds: Double) {
        let at = CMTime(seconds: (v.media.adjust?.inPoint ?? 0) + max(0, seconds), preferredTimescale: 600)
        v.player.seek(to: at, toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600))
    }
}
