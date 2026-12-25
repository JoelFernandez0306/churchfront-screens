import SwiftUI

/// The Import sheet's one step for a church moving off ProPresenter.
struct ProPresenterLibrarySection: View {
    @AppStorage("importProPresenterMedia") private var mediaFolder = true
    @State private var problem = ""
    private var library: ProPresenterLibrary { .shared }

    var body: some View {
        let here = ProPresenterLibrary.here
        VStack(alignment: .leading, spacing: 6) {
            Text("Switching from ProPresenter").font(Brand.font(13, .semibold))
            Text("Brings over every presentation, playlist, prop (as an overlay), picture and video. Open ProPresenter with Network turned on in its settings first, and its timers, messages and playlist arrangements come too. ProPresenter is not changed, and importing again brings what is new or changed there and keeps what you changed here.")
                .font(Brand.font(11)).foregroundStyle(Brand.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Import everything") { if let here { problem = ""; library.start(here, mediaFolder: mediaFolder) } }
                    .disabled(here == nil)
                    .help(here.map { "From \($0.workspace.path)" } ?? "No ProPresenter library was found on this Mac")
                Button("Choose a folder") { pick() }
                    .help("A ProPresenter folder copied from another computer, on a USB drive for example")
                Toggle("Include all of its media files", isOn: $mediaFolder)
                    .font(Brand.font(12))
                    .help("Off brings only the pictures and videos that slides use")
            }
            .disabled(library.working)
            if here == nil && !library.working && library.report == nil {
                Text("ProPresenter's library was not found on this Mac. Choose a folder to bring one from another computer.")
                    .font(Brand.font(11)).foregroundStyle(Brand.dim)
            }
            if let here, !library.working, library.report == nil {
                Text("Reads \((here.workspace.path as NSString).abbreviatingWithTildeInPath)")
                    .font(Brand.font(11)).foregroundStyle(Brand.dim).lineLimit(1).truncationMode(.middle)
            }
            if library.working {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(library.progress).font(Brand.font(11)).foregroundStyle(Brand.dim)
                }
            }
            if !problem.isEmpty { Text(problem).font(Brand.font(11)).foregroundStyle(Brand.dim) }
            if let r = library.report {
                ForEach(r.lines, id: \.self) { Text($0).font(Brand.font(12, .semibold)) }
                if !r.check.isEmpty {
                    Text("Check before the service").font(Brand.font(11, .semibold)).foregroundStyle(Brand.dim)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(r.check.enumerated()), id: \.offset) { Text($0.element).font(Brand.font(11)).textSelection(.enabled) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 120)
                }
                if let file = r.file {
                    Button("Show the full report in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            }
        }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a ProPresenter folder, or a folder of ProPresenter files"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let source = ProPresenterLibrary.source(in: url) else { problem = "No ProPresenter files were found in \(url.lastPathComponent)."; return }
        problem = ""
        library.start(source, mediaFolder: mediaFolder)
    }
}
