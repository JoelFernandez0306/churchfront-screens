import SwiftUI
import AppKit

/// Updates for the church's own build of the app, published as releases of its fork on GitHub.
/// The fork's CI makes each release from main: a zipped app tagged build-<CFBundleVersion>.
/// The app only checks and downloads by itself; it installs when the operator says so, and never while anything is live.
@MainActor
@Observable
final class ChurchUpdates {
    static let shared = ChurchUpdates()
    /// True from the moment an update starts quitting the app to swap it.
    nonisolated(unsafe) static var installing = false

    /// The latest release, by the repository's number, which stays the same when the repository is renamed, through GitHub's public REST API (docs.github.com/rest/releases/releases).
    static var latestURL: URL {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["CUESCREENS_UPDATES_URL"], let u = URL(string: s) { return u }
        #endif
        return URL(string: "https://api.github.com/repositories/1499203391/releases/latest")!
    }

    struct Release: Equatable {
        var build: String
        var page: URL
        var zip: URL
    }

    var latest: Release? = nil
    var status = ""
    var working = false

    /// This copy's build, set by Tools/make_app.sh. Empty when run outside an app bundle.
    static var currentBuild: String {
        Bundle.main.bundleURL.pathExtension == "app" ? (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") : ""
    }

    /// Builds are date stamps (yyyyMMdd.HHmmss), so a larger number is newer.
    static func isNewer(_ build: String, than current: String) -> Bool {
        guard let b = Double(build) else { return false }
        return b > (Double(current) ?? 0)
    }

    /// Reads a release from GitHub's JSON: the build from the tag, the zipped app from the assets.
    static func release(from data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = o["tag_name"] as? String, tag.hasPrefix("build-"),
              let page = (o["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = o["assets"] as? [[String: Any]],
              let zip = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true })?["browser_download_url"] as? String,
              let zipURL = URL(string: zip), zipURL.scheme == "https"
        else { return nil }
        return Release(build: String(tag.dropFirst("build-".count)), page: page, zip: zipURL)
    }

    /// A download is this app when it has this copy's bundle ID or the one a later build may move to
    /// (`EarlierNames.newBundleID`), so a copy with this updater can take that build too.
    static func isThisApp(_ id: String?, current: String? = Bundle.main.bundleIdentifier) -> Bool {
        guard let id else { return false }
        return id == current || id == EarlierNames.newBundleID
    }

    var updateAvailable: Bool { latest.map { Self.isNewer($0.build, than: Self.currentBuild) } ?? false }

    /// Anything on a screen or playing. Installing quits the app, which would take it off the screens.
    static var somethingLive: Bool {
        let l = Live.shared
        return l.slide != nil || l.announcement != nil || l.media != nil || l.audio != nil || l.message != nil || !l.props.isEmpty
            || CameraCues.shared.activeID != nil
    }

    /// Checks a minute after launch, then every three hours, and notes a new build in the activity log.
    /// Between 2 and 4 in the morning, when no service is running, a waiting build installs by itself,
    /// but only if nothing is on the screens. Checked every 20 minutes so the window is never missed.
    func start() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            var lastCheck = Date.distantPast
            while true {
                let now = Date()
                if now.timeIntervalSince(lastCheck) >= 3 * 3600 || Self.isNightWindow(now) && now.timeIntervalSince(lastCheck) >= 3600 {
                    await check(quiet: true)
                    lastCheck = now
                }
                if Self.isNightWindow(Date()), updateAvailable, !Self.somethingLive, !working {
                    Live.shared.log("Update: installing overnight while nothing is on the screens.")
                    await install()
                }
                try? await Task.sleep(for: .seconds(20 * 60))
            }
        }
    }

    /// 2:00 to 3:59 in the Mac's own time: no church service runs then.
    static func isNightWindow(_ date: Date, calendar: Calendar = .current) -> Bool {
        (2..<4).contains(calendar.component(.hour, from: date))
    }

    /// The app menu's Check for Updates: checks now, then offers the install, or says it is up to date.
    func checkFromMenu() {
        Task { @MainActor in
            await check()
            let alert = NSAlert()
            if updateAvailable, let r = latest {
                alert.messageText = "Build \(r.build) is ready"
                alert.informativeText = "Installing quits Innovation Screens and opens it again in a few seconds. Do it between services. If you wait, it installs by itself between 2 and 4 AM when nothing is on the screens."
                alert.addButton(withTitle: "Install now")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn {
                    await install()
                    if !status.isEmpty, NSApp.isRunning { let a = NSAlert(); a.messageText = status; a.runModal() }
                }
            } else {
                alert.messageText = latest == nil ? "Could not check for updates" : "Innovation Screens is up to date"
                alert.informativeText = latest == nil ? "The update page could not be reached. Check the internet connection and try again." : "This is the latest build (\(Self.currentBuild.isEmpty ? "development" : Self.currentBuild))."
                alert.runModal()
            }
        }
    }

    func check(quiet: Bool = false) async {
        working = true
        defer { working = false }
        var req = URLRequest(url: Self.latestURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, let r = Self.release(from: data) else {
            if !quiet { status = "Could not reach the update page." }
            return
        }
        let wasNew = updateAvailable
        latest = r
        if updateAvailable {
            status = "Build \(r.build) is ready to install."
            if !wasNew { Live.shared.log("Update: build \(r.build) is ready. Settings, Updates.") }
        } else {
            status = "This is the latest build."
        }
    }

    /// Downloads the new app, then quits; a small script swaps the app in place and opens it again.
    func install() async {
        guard let r = latest, updateAvailable else { return }
        guard !Self.somethingLive else { status = "Clear the screens first. Installing quits the app for a few seconds."; return }
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app", FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            status = "This copy can't be replaced here. Move the app to Applications first."
            return
        }
        working = true
        defer { working = false }
        status = "Downloading build \(r.build)…"
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("screens-update-\(r.build)")
        try? fm.removeItem(at: dir)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let (file, resp) = try await URLSession.shared.download(from: r.zip)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { status = "The download failed."; return }
            let zip = dir.appendingPathComponent("update.zip")
            try fm.moveItem(at: file, to: zip)
            guard await Self.runOff("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) == 0 else { status = "The download could not be opened."; return }
        } catch { status = "The download failed: \(error.localizedDescription)"; return }
        guard let new = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist")),
              Self.isThisApp(info["CFBundleIdentifier"] as? String)
        else { status = "The download is not a working copy of this app."; return }
        guard await Self.runOff("/usr/bin/codesign", ["--verify", "--deep", new.path]) == 0 else { status = "The download is not a working copy of this app."; return }
        guard !Self.somethingLive else { status = "Clear the screens first. Installing quits the app for a few seconds."; return }
        swapAndRelaunch(old: app, new: new)
    }

    /// Runs a tool off the main thread, so a large unzip doesn't freeze the operator window.
    private static func runOff(_ tool: String, _ args: [String]) async -> Int32 {
        await Task.detached { ChurchUpdates.run(tool, args) }.value
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// The installer script: waits for the app itself to quit (at most a minute), stops the screens engine and its
    /// guard if they stayed up (they outlive the app on purpose, so waiting for every process from the old copy
    /// waited for ever and the app never came back), moves the old app aside, puts the new one in its place, and
    /// opens it. If the move fails, the old app comes back and opens. Each step is written to the update log.
    nonisolated static let installScript = """
        old="$1"; new="$2"; app="$3"; log="$4"
        exec >>"$log" 2>&1
        echo "$(date) installing $new over $old"
        i=0; while kill -0 "$app" 2>/dev/null && [ $i -lt 120 ]; do sleep 0.5; i=$((i+1)); done
        pkill -f -- "$old/Contents/MacOS/.* --screens-guard"; sleep 0.3
        pkill -f -- "$old/Contents/MacOS/.* --screens-engine"
        i=0; while pgrep -f -- "$old/Contents/MacOS/.* --screens-(engine|guard)" >/dev/null && [ $i -lt 10 ]; do sleep 0.5; i=$((i+1)); done
        pkill -9 -f -- "$old/Contents/MacOS/.* --screens-(engine|guard)"
        rm -rf "$old.previous"
        if mv "$old" "$old.previous" && mv "$new" "$old"; then rm -rf "$old.previous"; echo "swapped"
        else [ -d "$old.previous" ] && [ ! -d "$old" ] && mv "$old.previous" "$old"; echo "swap failed, kept the old app"; fi
        sleep 1
        /usr/bin/open "$old" || { sleep 2; /usr/bin/open "$old"; }
        echo "$(date) opened, status $?"
        """

    private func swapAndRelaunch(old: URL, new: URL) {
        try? FileManager.default.createDirectory(at: Watchdog.folder, withIntermediateDirectories: true)
        let log = Watchdog.folder.appendingPathComponent("Update.log").path
        let script = Self.installScript
        let argv = ["/bin/sh", "-c", script, "screens-update", old.path, new.path,
                    String(ProcessInfo.processInfo.processIdentifier), log]
        var attr = posix_spawnattr_t(nil as OpaquePointer?)
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))   // outlives the app
        var pid: pid_t = 0
        let cargs = argv.map { strdup($0) } + [nil]
        let rc = posix_spawn(&pid, "/bin/sh", nil, &attr, cargs, environ)
        cargs.forEach { free($0) }
        posix_spawnattr_destroy(&attr)
        guard rc == 0 else { status = "Could not start the installer."; return }
        Live.shared.log("Update: installing build \(latest?.build ?? "")")
        // The update quits without the Quit question (an overnight install has nobody to answer it); the
        // library is saved on the way out as on any quit.
        Self.installing = true
        NSApp.terminate(nil)
    }
}

/// Settings, Updates: this build, the latest one, and the install button.
struct ChurchUpdatesSettings: View {
    @State private var updates = ChurchUpdates.shared

    var body: some View {
        Section("Updates") {
            Text("New builds of the church's copy come from its GitHub page. The app checks by itself. Press Install between services, or use Check for Updates in the app menu; otherwise a new build installs by itself between 2 and 4 AM. It never installs while anything is on the screens.")
                .font(Signal.sans(12)).foregroundStyle(.secondary)
            HStack {
                Text(ChurchUpdates.currentBuild.isEmpty ? "Development build" : "This build: \(ChurchUpdates.currentBuild)")
                Spacer()
                Text(updates.working ? "Checking…" : updates.status).foregroundStyle(.secondary)
            }
            HStack {
                Button("Check now") { Task { await updates.check() } }.disabled(updates.working)
                if updates.updateAvailable, let r = updates.latest {
                    Button("Install build \(r.build)") { Task { await updates.install() } }.disabled(updates.working)
                    Button("What's new") { NSWorkspace.shared.open(r.page) }.buttonStyle(.link)
                }
            }
        }
    }
}
