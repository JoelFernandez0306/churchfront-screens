import Foundation

/// The church's copy used to be called Churchfront Screens. An update goes in where the old copy was, so that
/// copy's file is still named "Churchfront Screens.app". The first launch renames it to "Innovation Screens.app" in
/// the same folder and opens it again. The library, settings and keys aren't in the app, so nothing else moves.
enum NewName {
    static let oldFile = "Churchfront Screens.app"
    static let newFile = "Innovation Screens.app"
    /// Passed when the rename didn't work, so the app opens under the old name instead of trying for ever.
    static let keepFlag = "--keep-name"

    /// Where the app at `app` should move to, or nil to leave it: only a copy still under the old name, in a folder
    /// that can be changed, with no other copy already there under the new one.
    static func target(for app: URL, arguments: [String]) -> URL? {
        let folder = app.deletingLastPathComponent()
        let new = folder.appendingPathComponent(newFile)
        guard app.lastPathComponent == oldFile, !arguments.contains(keepFlag),
              !FileManager.default.fileExists(atPath: new.path),
              FileManager.default.isWritableFile(atPath: folder.path) else { return nil }
        return new
    }

    /// Waits for the app ($3) to quit, renames it, and opens it.
    static let script = """
        while kill -0 "$3" 2>/dev/null; do sleep 0.2; done
        if [ ! -e "$2" ] && mv "$1" "$2"; then /usr/bin/open "$2"; else /usr/bin/open "$1" --args --keep-name; fi
        """

    static func takeIfNeeded() {
        // A test run or a copy pointed at another library is started by hand and stays as it is.
        guard !ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("CUESCREENS_") }) else { return }
        let old = Bundle.main.bundleURL
        guard let new = target(for: old, arguments: CommandLine.arguments) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", old.path, new.path, String(ProcessInfo.processInfo.processIdentifier)]
        guard (try? p.run()) != nil else { return }
        exit(0)
    }
}
