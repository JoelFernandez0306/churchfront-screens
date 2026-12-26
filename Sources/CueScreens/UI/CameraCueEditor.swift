import AppKit
import SwiftUI

/// The camera cue's settings in a window of their own, so the service can go on in the main window behind it.
@MainActor
final class CameraCueWindow: NSObject, NSWindowDelegate {
    private static let shared = CameraCueWindow()
    private var window: NSWindow?

    static func open(_ id: UUID) { shared.show(id) }

    private func show(_ id: UUID) {
        let w = window ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Camera cue"
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentViewController = NSHostingController(rootView: CameraCueEditor(cueID: id))
        w.setContentSize(NSSize(width: 1040, height: 660))   // the hosting controller had sized it to its smallest
        if window == nil { w.center() }
        w.delegate = self
        window = w
        w.makeKeyAndOrderFront(nil)
    }

    /// Lets go of the preview's camera with the window.
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
    }
}

/// Camera, screens and words on the right; how it will look on the left, over the camera itself when it is on.
struct CameraCueEditor: View {
    var cueID: UUID
    var store = Store.shared
    @State private var nearby: [MediaRef] = []
    @State private var dragFrom: Double?
    @State private var ndiMissing = NDIFeed.runtime == nil

    /// Public domain.
    private static let sample = "Amazing grace how sweet the sound\nThat saved a wretch like me"

    private var cue: Binding<CameraCue> {
        Binding(get: { store.show.cameraCues.first { $0.id == cueID } ?? CameraCue(id: cueID) },
                set: { new in store.editShow { s in if let i = s.cameraCues.firstIndex(where: { $0.id == cueID }) { s.cameraCues[i] = new } } })
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Name", text: cue.name).textFieldStyle(.plain).font(Signal.sans(20, .bold))
                preview
                Text(cue.wrappedValue.showWords ? "Drag the picture up or down to move the words. The words follow the live slide."
                                                : "The camera alone, with no words.")
                    .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                Text("Only the screens ticked here change. The live stream keeps whatever the video director picks in OBS.")
                    .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Hairline(vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    cameraSection
                    screensSection
                    wordsSection
                }
                .padding(16)
            }
            .frame(width: 330)
            .background(Brand.panel)
        }
        .background(Signal.bg)
        .foregroundStyle(Signal.ink)
        .task {
            while !Task.isCancelled {
                findCameras()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func findCameras() {
        // Not this app's own outputs, also those sent under a name of their own.
        let own = store.show.screens.compactMap(NDIOutputs.sourceName(of:))
        let ndi = NDIFeed.runtime == nil ? [] : NDIFeed.shared.sources()
            .filter { s in !s.contains("(" + NDIOutputs.prefix) && !own.contains { s.hasSuffix("(\($0))") } }.map(NDIFeed.ref(for:))
        let found = ndi + CameraFeed.devices().map(CameraFeed.ref(for:))
        if found.map(\.path) != nearby.map(\.path) { nearby = found }
    }

    // MARK: Preview

    private var preview: some View {
        GeometryReader { geo in
            let scale = geo.size.height / canvasSize.height
            CanvasFit {
                ZStack {
                    if let source = cue.wrappedValue.source {
                        FeedFillView(media: source, whole: cue.wrappedValue.wholePicture).id(source.path)
                    } else {
                        LinearGradient(colors: [Color(white: 0.32), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                        Text("Choose the camera on the right").font(Signal.sans(56, .semibold)).foregroundStyle(Color(white: 0.7))
                    }
                    if cue.wrappedValue.showWords {
                        LowerThirdView(design: cue.wrappedValue.words, words: Self.sample)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    guard cue.wrappedValue.showWords else { return }
                    let from = dragFrom ?? cue.wrappedValue.words.bottom
                    dragFrom = from
                    cue.wrappedValue.words.bottom = min(860, max(0, (from - v.translation.height / scale).rounded()))
                }
                .onEnded { _ in dragFrom = nil })
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Signal.rSM))
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.line))
    }

    // MARK: Settings

    private var sourcePath: Binding<String> {
        Binding(get: { cue.wrappedValue.source?.path ?? "" },
                set: { path in
                    guard path != cue.wrappedValue.source?.path else { return }
                    cue.wrappedValue.source = nearby.first { $0.path == path }
                })
    }

    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Camera")
            Picker("Camera", selection: sourcePath) {
                Text("Choose…").tag("")
                if let s = cue.wrappedValue.source, !nearby.contains(where: { $0.path == s.path }) {
                    Text("\(s.name) (not on right now)").tag(s.path)
                }
                ForEach(nearby, id: \.path) { Text($0.name).tag($0.path) }
            }
            .labelsHidden()
            if ndiMissing {
                NDIMissingNotice { ndiMissing = false }
            } else {
                Text("Open the camera app on the phone, on the same network as this Mac, and it appears here.")
                    .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
            // NDI's license asks for a link to ndi.video wherever NDI is offered.
            Link("NDI® at ndi.video", destination: URL(string: "https://ndi.video")!).font(Signal.mono(11))
            Picker("Picture", selection: cue.wholePicture) {
                Text("Fill the screen").tag(false)
                Text("Show it whole").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
        }
    }

    private var screensSection: some View {
        let screens = store.show.screens.filter(\.enabled)
        let on = cue.wrappedValue.screenIDs(in: store.show.screens)
        return VStack(alignment: .leading, spacing: 8) {
            Caps("Screens")
            ForEach(screens) { s in
                Toggle(isOn: Binding(get: { on.contains(s.id) }, set: { tick in
                    cue.wrappedValue.screens = screens.map(\.id).filter { $0 == s.id ? tick : on.contains($0) }
                })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.role == .stage ? "\(s.name) (stage, no words)" : s.name)
                        if CameraCue.mayFeedStream(s) {
                            Text("This one may go to the live stream").font(Signal.sans(11)).foregroundStyle(Signal.warning)
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
    }

    private var wordsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caps("Words")
            Toggle("Show the words over the picture", isOn: cue.showWords).toggleStyle(.checkbox)
            if cue.wrappedValue.showWords {
                slider("Word size", cue.words.line1.size, 30...140)
                slider("From the bottom", cue.words.bottom, 0...860)
                slider("Bar height", cue.words.height, 80...500)
                slider("Bar width", cue.words.width, 600...1920)
                HStack {
                    Text("Bar darkness").foregroundStyle(Signal.inkMuted).frame(width: 104, alignment: .leading)
                    Slider(value: cue.words.bar.a, in: 0...1)
                    Text("\(Int(cue.wrappedValue.words.bar.a * 100))%").font(Signal.mono(11)).frame(width: 38, alignment: .trailing)
                }
                Toggle("Fit the bar to the words", isOn: cue.words.growsWithText).toggleStyle(.checkbox)
                ColorPicker("Bar color", selection: Binding(get: { cue.wrappedValue.words.bar.color }, set: { cue.wrappedValue.words.bar = RGBA($0) }))
                DisclosureGroup("Font, color and more") {
                    ThemeTextInspector(style: cue.words.line1).padding(.top, 6)
                }
                PillButton(title: "Start over") { cue.wrappedValue.words = CameraCue.startingWords }
            }
            Toggle("Messages still show, such as a nursery call", isOn: cue.showMessages).toggleStyle(.checkbox)
        }
    }

    private func slider(_ label: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).foregroundStyle(Signal.inkMuted).frame(width: 104, alignment: .leading)
            Slider(value: v, in: range)
            Text("\(Int(v.wrappedValue))").font(Signal.mono(11)).frame(width: 38, alignment: .trailing)
        }
    }
}
