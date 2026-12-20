import AppKit

/// Says so at launch when the library's settings (looks, themes, screens, macros: show.json) could not be read,
/// instead of quietly running on the starting set. Otherwise every change made that session seems to vanish at
/// the next launch, and nobody knows why. The usual cause after an update is macOS asking again whether the app
/// may use the Documents folder: each church build is a new app to macOS until it is allowed.
@MainActor
enum LibraryWarning {
    /// The message for this launch, or nil when the settings loaded.
    static func message(locked: Bool, movedAside: URL?, folder: URL) -> String? {
        if locked {
            return "Churchfront Screens could not open its settings file in \(folder.path). It is running on the starting looks and themes, and changes made now will not be kept.\n\nIf macOS asked whether the app may use your Documents folder, allow it in System Settings, Privacy and Security, Files and Folders, then quit and open the app again."
        }
        if let movedAside {
            return "Churchfront Screens could not read its settings file, so it started with the starting looks and themes. The old file is kept as \(movedAside.lastPathComponent) in \(folder.path). Settings, Library and Backups can restore last night's backup."
        }
        return nil
    }

    static func showIfNeeded() {
        let store = Store.shared
        guard let text = message(locked: store.showFileLocked, movedAside: store.showMovedAside, folder: store.root) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let a = NSAlert()
            a.messageText = "Your looks and themes did not load"
            a.informativeText = text
            a.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }
}
