import Foundation
import Observation

/// Runs the camera cues: at most one is on. It sits beside `Live` rather than on its media layer, so slides,
/// the tracks and section macros keep changing the normal picture underneath, and turning the cue off shows
/// whatever is current then.
@MainActor
@Observable
final class CameraCues {
    static let shared = CameraCues()

    enum Phase: Equatable {
        case off
        case waiting(UUID, since: Date)     // connecting: the screens stay as they are until a picture arrives
        case on(UUID, since: Date)
    }
    private(set) var phase: Phase = .off
    /// The picture on the cue's screens. Nil unless a cue is on.
    private(set) var media: MediaRef?
    /// The picture has stopped arriving; the screens hold its last frame.
    private(set) var stalled = false
    /// Every picture shown since launch, and whether it is shown whole. One fading out still needs its entry.
    private var shown: [UUID: Bool] = [:]
    /// The source asked for: `media`, or one about to replace it.
    @ObservationIgnored private var wanted: MediaRef?
    @ObservationIgnored private var timer: Timer?

    private static let fade = Transition(kind: .dissolve, duration: 0.6)

    // MARK: Reading

    var activeID: UUID? {
        switch phase {
        case .off: nil
        case .waiting(let id, since: _), .on(let id, since: _): id
        }
    }
    var isOn: Bool { if case .on = phase { true } else { false } }

    /// The cue whose picture is up, as it is set up now.
    var showing: CameraCue? {
        guard case .on(let id, since: _) = phase else { return nil }
        return Store.shared.show.cameraCues.first { $0.id == id }
    }

    /// The cue that has this screen right now.
    func cue(on screenID: UUID) -> CameraCue? {
        guard let c = showing, media != nil, c.screenIDs(in: Store.shared.show.screens).contains(screenID) else { return nil }
        return c
    }
    func media(on screenID: UUID) -> MediaRef? { cue(on: screenID) == nil ? nil : media }

    /// Pictures from a cue are drawn from their own feed, not the media layer's.
    func owns(_ m: MediaRef) -> Bool { shown[m.id] != nil }
    func showsWhole(_ m: MediaRef) -> Bool { shown[m.id] ?? false }

    // MARK: The button

    /// On, or back to normal. False when the cue still needs a source or a screen.
    @discardableResult
    func press(_ id: UUID) -> Bool {
        if activeID == id { end(); return true }
        return start(id)
    }

    @discardableResult
    func start(_ id: UUID) -> Bool {
        guard let c = Store.shared.show.cameraCues.first(where: { $0.id == id }), let source = c.source,
              !c.screenIDs(in: Store.shared.show.screens).isEmpty else { return false }
        end()
        want(source)
        phase = .waiting(id, since: Date())
        Live.shared.log("\(c.name): waiting for \(source.name)")
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        check()
        return true
    }

    /// Gives the screens back.
    func end() {
        guard activeID != nil else { return }
        if isOn {
            Live.shared.mediaTransitionNow = Self.fade
            Live.shared.log("\(showing?.name ?? "Camera cue"): off, back to normal")
        }
        timer?.invalidate(); timer = nil
        let old = media, asked = wanted
        media = nil; wanted = nil; stalled = false
        phase = .off
        if let old { releaseAfterFade(old) }
        if let asked, asked.id != old?.id { FillFeeds.shared.release(asked) }
    }

    /// Follows edits to the cue while it is on: a deleted cue ends, another source comes in when it has a picture.
    func showChanged() {
        guard let id = activeID else { return }
        guard let c = Store.shared.show.cameraCues.first(where: { $0.id == id }), let source = c.source else { end(); return }
        if source.path != wanted?.path { want(source) }
        if let m = media, shown[m.id] != c.wholePicture { shown[m.id] = c.wholePicture }
    }

    // MARK: Feeds

    private func want(_ m: MediaRef) {
        FillFeeds.shared.retain(m)
        if let w = wanted, w.id != media?.id { FillFeeds.shared.release(w) }
        wanted = m
    }

    private func releaseAfterFade(_ m: MediaRef) {
        let wait = max(Self.fade.seconds, Live.shared.mediaOverlap)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { MainActor.assumeIsolated { FillFeeds.shared.release(m) } }
    }

    private func check() {
        guard let wanted else { return }
        if media?.id != wanted.id, FillFeeds.shared.isArriving(wanted) { show(wanted) }
        let stopped = media.map { !FillFeeds.shared.isArriving($0) } ?? false
        if stopped != stalled { stalled = stopped }
    }

    private func show(_ m: MediaRef) {
        guard let id = activeID, let c = Store.shared.show.cameraCues.first(where: { $0.id == id }) else { return }
        let old = media
        shown[m.id] = c.wholePicture
        Live.shared.mediaTransitionNow = Self.fade
        media = m
        if case .waiting = phase { phase = .on(id, since: Date()) }
        if let old { releaseAfterFade(old) }
        Live.shared.log("\(c.name): \(m.name) is on the screens")
    }

    /// The screens engine draws what the app has on.
    func mirror(_ id: UUID?) {
        guard id != activeID else { return }
        if let id { start(id) } else { end() }
    }

    #if DEBUG
    /// Self-tests have no camera: puts the waiting cue on as if its first frame had arrived.
    func pictureArrivedForTest() {
        timer?.invalidate(); timer = nil
        if let wanted { show(wanted) }
    }
    #endif
}
