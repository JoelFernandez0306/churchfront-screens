import SwiftUI

/// The church website: its address and the slides key, kept in the keychain.
struct ChurchPlatformSettings: View {
    @State private var site = ""
    @State private var key = ""
    @State private var status = ChurchPlatform.connected ? "Connected" : "Not connected"
    @State private var connected = ChurchPlatform.connected
    @State private var working = false
    @State private var sharing = false
    @State private var shared = ""

    var body: some View {
        Section("Church website") {
            Text("Pull each Sunday's songs, with their words, keys and chord charts, from the church's own website. Paste the website's address and the slides key (SCREENS_TOKEN in the website's settings). They stay in this Mac's keychain.")
                .font(Signal.sans(12)).foregroundStyle(.secondary)
            TextField("Website address, https://…", text: $site)
            SecureField("Slides key", text: $key)
            HStack {
                Button("Save and test") {
                    do {
                        try ChurchPlatform.save(site: site, token: key)
                        site = ""; key = ""; connected = ChurchPlatform.connected
                        test()
                    } catch { status = error.localizedDescription }
                }
                .disabled(site.isEmpty || key.isEmpty || working)
                if connected {
                    Button("Test") { test() }.disabled(working)
                    Button("Disconnect") { ChurchPlatform.disconnect(); connected = false; status = "Not connected" }.disabled(working)
                }
                Spacer()
                Text(working ? "Checking…" : status).foregroundStyle(.secondary)
            }
            if connected {
                HStack {
                    Button(sharing ? "Sending…" : "Send song words to the website") { share() }.disabled(sharing || working)
                    Spacer()
                    Text(shared).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Text("Do this once on the Mac that has your songs. The website keeps the words, so every plan brings its slides to any Mac. Songs that already have words there are left alone.")
                    .font(Signal.sans(12)).foregroundStyle(.secondary)
            }
        }
    }

    private func share() {
        sharing = true; shared = ""
        Task { @MainActor in
            do {
                let r = try await ChurchPlatform.shareLibrary()
                shared = "Words added to \(r.words) \(r.words == 1 ? "song" : "songs"), chords to \(r.charts). \(r.missing) on the website still have none."
            } catch { shared = error.localizedDescription }
            sharing = false
        }
    }

    private func test() {
        working = true
        Task { @MainActor in
            do {
                let plans = try await ChurchPlatform.plans()
                status = plans.isEmpty ? "Connected, no upcoming services" : "Connected: next is \(plans[0].label)"
            } catch { status = error.localizedDescription }
            working = false
        }
    }
}

/// The church website in the Import sheet: the upcoming services, each one click to a playlist.
struct ChurchPlanImport: View {
    @State private var plans: [ChurchPlatform.Plan] = []
    @State private var status = ""
    @State private var lines: [String] = []
    @State private var busy: String? = nil
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Church website").font(Brand.font(13, .semibold))
            if !ChurchPlatform.connected {
                Text("Connect the church website in Settings, General to bring in each Sunday's plan here.").font(Brand.font(11)).foregroundStyle(Brand.dim)
            } else {
                HStack {
                    Button(loading ? "Loading" : (plans.isEmpty ? "Show upcoming services" : "Refresh"), action: load).disabled(loading || busy != nil)
                    Spacer()
                }
                ForEach(plans) { p in
                    HStack {
                        Text(p.label).font(Brand.font(12))
                        Spacer()
                        Button(busy == p.id ? "Importing" : "Make playlist") { importPlan(p) }.disabled(busy != nil)
                    }
                }
                if !status.isEmpty { Text(status).font(Brand.font(11)).foregroundStyle(Brand.dim).textSelection(.enabled) }
                if !lines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(lines, id: \.self) { Text($0).font(Brand.font(11)) }
                        }
                    }.frame(maxHeight: 120)
                }
            }
        }
    }

    private func load() {
        loading = true; status = ""
        Task { @MainActor in
            do { plans = try await ChurchPlatform.plans(); if plans.isEmpty { status = "No upcoming services on the website." } }
            catch { status = error.localizedDescription }
            loading = false
        }
    }

    private func importPlan(_ p: ChurchPlatform.Plan) {
        busy = p.id; status = ""; lines = []
        Task { @MainActor in
            do {
                let r = try await ChurchPlatform.importPlan(p.id)
                status = "Made the playlist \(r.playlist)."
                lines = r.lines
            } catch { status = error.localizedDescription }
            busy = nil
        }
    }
}
