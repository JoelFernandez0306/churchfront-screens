import SwiftUI

/// The words and the download for a Mac without the shared NDI runtime. Having NDI in another app is not enough:
/// that app's copy is inside its own bundle and belongs to it (see NDIBridge.c for where the shared one is looked for).
enum NDIRuntime {
    static let missing = "This Mac needs the free NDI runtime, even if another app here already uses NDI: that app keeps its own copy."
    /// For the log and Claude, where there is no button.
    static let missingWithLink = missing + " Get it at \(download.absoluteString)"
    /// NDI's own Mac installer, which puts libndi.dylib in /usr/local/lib. Its address is on the DistroAV wiki
    /// (github.com/DistroAV/DistroAV/wiki/1.-Installation), and the folder is in "Dynamic Loading of NDI Libraries"
    /// (docs.ndi.video).
    static let download = URL(string: "https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg")!
}

/// Shown where NDI is chosen while the runtime is missing: why, and a button for the installer. It keeps looking, so
/// NDI outputs start as soon as the installer is done, without opening the app again.
struct NDIMissingNotice: View {
    var found: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(NDIRuntime.missing)
                .font(Signal.bodySm).foregroundStyle(Signal.warning).fixedSize(horizontal: false, vertical: true)
            Link("Download the NDI runtime for Mac", destination: NDIRuntime.download).font(Signal.bodySm)
        }
        .task {
            while !Task.isCancelled {
                if NDIFeed.runtime != nil {
                    OutputWindows.shared.sync()
                    found()
                    return
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
}
