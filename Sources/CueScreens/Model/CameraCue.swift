import Foundation

/// A live camera kept ready behind one button: a phone's NDI camera at a baptism, shown on the side screens so the
/// balcony can see. Pressing the button puts the picture on the cue's screens, over whatever the look shows there;
/// pressing it again gives those screens back. The look, the live slide and the media layer are never changed, so
/// there is nothing to put back afterwards. The words can show in a bar over the picture, in a design of their own.
struct CameraCue: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = "Camera Cue"
    /// The NDI source or camera; nil until one is picked.
    var source: MediaRef? = nil
    /// The screens it takes; nil picks the room's side screens (`automaticScreens`).
    var screens: [UUID]? = nil
    /// The whole picture with black around it, instead of filling the screen and cropping.
    var wholePicture = false
    var showWords = true
    /// How the live slide's words look over the picture.
    var words = CameraCue.startingWords
    /// Messages (a nursery call) still show on its screens, where the look shows them.
    var showMessages = true

    init(id: UUID = UUID(), name: String = "Camera Cue") { self.id = id; self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "Camera Cue"
        source = try? c.decode(MediaRef.self, forKey: .source)
        screens = try? c.decode([UUID].self, forKey: .screens)
        wholePicture = (try? c.decode(Bool.self, forKey: .wholePicture)) ?? false
        showWords = (try? c.decode(Bool.self, forKey: .showWords)) ?? true
        words = (try? c.decode(LowerThird.self, forKey: .words)) ?? CameraCue.startingWords
        showMessages = (try? c.decode(Bool.self, forKey: .showMessages)) ?? true
    }

    /// The cue every library starts with.
    static var baptism: CameraCue {
        CameraCue(id: UUID(uuidString: "6B1D0C52-7A54-4E0B-9C0A-3F5B2E8D7A11")!, name: "Baptism Cue")
    }

    /// A wide, centered bar low on the picture, large enough to read from the back row.
    static var startingWords: LowerThird {
        var t = LowerThird(name: "Words over the camera")
        t.position = .center
        t.width = 1720; t.height = 190; t.bottom = 60; t.padding = 44
        t.bar = RGBA(r: 0, g: 0, b: 0, a: 0.6)
        t.corner = 14; t.accent = nil; t.split = .none; t.maxLines = 2
        t.line1.size = 64; t.line1.weight = 700; t.line1.hAlign = .center
        t.motion = .fade; t.duration = 0.3; t.textDelay = 0
        t.textBuild = nil
        return t
    }

    // MARK: Which screens

    func screenIDs(in all: [ScreenConfig]) -> [UUID] {
        guard let picked = screens else { return Self.automaticScreens(all) }
        return all.filter { $0.enabled && picked.contains($0.id) }.map(\.id)
    }

    /// The room's side screens by name, or every screen in the room when none is named that. Never a screen that
    /// may feed the live stream: the stream keeps what its director chose.
    static func automaticScreens(_ all: [ScreenConfig]) -> [UUID] {
        let room = all.filter { $0.enabled && $0.role == .audience && isInRoom($0) }
        let side = room.filter { $0.name.localizedCaseInsensitiveContains("side") }
        return (side.isEmpty ? room : side).map(\.id)
    }

    private static func isInRoom(_ s: ScreenConfig) -> Bool {
        guard !s.name.localizedCaseInsensitiveContains("stream") else { return false }
        switch s.output {
        case .display, .window, .decklinkGroup: return true
        case .decklink(_, _, let keyer): return !keyer
        case .decklinkFillKey, .ndi, .none: return false
        }
    }

    /// Goes out over the network or as a key, so it probably reaches the streaming computer.
    static func mayFeedStream(_ s: ScreenConfig) -> Bool {
        switch s.output {
        case .ndi, .decklinkFillKey: return true
        case .decklink(_, _, let keyer): return keyer
        case .display, .window, .decklinkGroup, .none: return s.name.localizedCaseInsensitiveContains("stream")
        }
    }

    /// What a screen shows while this cue is on it, in place of `look`'s setting for that screen.
    func screenLook(over look: ScreenLook) -> ScreenLook {
        var l = ScreenLook(layers: [.media], stageLayoutID: look.stageLayoutID)
        if showWords { l.layers.insert(.slide); l.lowerThirdID = words.id }
        if showMessages, look.layers.contains(.messages) { l.layers.insert(.messages) }
        return l
    }
}
