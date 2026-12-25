import SwiftUI

/// "Import from Planning Center…" in a playlist's right-click menu.
struct PlanningCenterMenuItem: View {
    var playlist: Playlist
    var body: some View {
        Button("Import from Planning Center…") {
            if UIState.shared.allows(.editPlaylist) { UIState.shared.planningCenterFor = playlist }
        }
    }
}

/// Picks a Planning Center service and adds its worship songs to one playlist. Asks for the church's token first
/// when this Mac has none.
struct PlanningCenterSheet: View {
    var playlist: Playlist
    @Environment(\.dismiss) private var dismiss
    @State private var connected = PlanningCenter.signedIn || PlanningCenter.testToken != nil
    @State private var types: [PlanningCenter.ServiceType] = []
    @AppStorage("planningCenterServiceType") private var type = ""
    @State private var coming: [PlanningCenter.Plan] = []
    @State private var recent: [PlanningCenter.Plan] = []
    @State private var status = ""
    @State private var lines: [String] = []
    @State private var loading = false
    @State private var busy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from Planning Center").font(Brand.font(16, .semibold))
            Text("Adds a service's worship songs to the end of \(playlist.name). Only songs come in, and songs already there are not added twice.")
                .font(Brand.font(12)).foregroundStyle(Brand.dim).fixedSize(horizontal: false, vertical: true)
            if !connected {
                Form { PlanningCenterSettings(saved: { connected = true }) }.formStyle(.grouped).scrollContentBackground(.hidden)
                    .frame(height: 250)
            } else {
                if types.count > 1 {
                    Picker("Service type", selection: $type) { ForEach(types, id: \.id) { Text($0.name).tag($0.id) } }
                        .disabled(busy != nil)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if !coming.isEmpty { Caps("Coming up"); ForEach(coming, id: \.id, content: row) }
                        if !recent.isEmpty { Caps("Recent").padding(.top, coming.isEmpty ? 0 : 8); ForEach(recent, id: \.id, content: row) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
                if !lines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { Text($0.element).font(Brand.font(11)) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                }
            }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Text(status).font(Brand.font(11)).foregroundStyle(Brand.dim).textSelection(.enabled)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        // Asked again when the token is saved or another service type is picked; the request before it is dropped.
        .task(id: "\(connected) \(type)") { if connected { await load() } }
    }

    private func row(_ p: PlanningCenter.Plan) -> some View {
        HStack {
            Text(p.dates.isEmpty ? "No date" : p.dates).font(Brand.font(12))
            if !p.title.isEmpty { Text(p.title).font(Brand.font(11)).foregroundStyle(Brand.dim).lineLimit(1) }
            Spacer()
            Button(busy == p.id ? "Importing" : "Import songs") { importSongs(p) }.disabled(busy != nil)
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            if types.isEmpty { types = try await PlanningCenter.serviceTypes() }
            guard let first = types.first else { status = "This Planning Center account has no service types."; return }
            // The type picked last time, unless it is gone. Setting it starts this again.
            guard types.contains(where: { $0.id == type }) else { type = first.id; return }
            let next = try await PlanningCenter.plans(type), past = try await PlanningCenter.recentPlans(type)
            guard !Task.isCancelled else { return }
            coming = next
            recent = past.filter { p in !next.contains { $0.id == p.id } }
            status = next.isEmpty && past.isEmpty ? "No services here yet." : ""
        } catch {
            if !Task.isCancelled { coming = []; recent = []; status = error.localizedDescription }
        }
    }

    private func importSongs(_ p: PlanningCenter.Plan) {
        guard UIState.shared.allows(.editPlaylist) else { return }
        busy = p.id; status = ""; lines = []
        let type = type
        Task { @MainActor in
            do {
                lines = try await PlanningCenter.importSongs(serviceType: type, plan: p.id, into: playlist.id)
                let there = lines.filter { $0.hasSuffix("already in this playlist") }.count
                status = lines.isEmpty ? "That service has no songs yet."
                    : "Added \(lines.count - there) song\(lines.count - there == 1 ? "" : "s")" + (there > 0 ? ", \(there) already there." : ".")
            } catch { status = error.localizedDescription }
            busy = nil
        }
    }
}
