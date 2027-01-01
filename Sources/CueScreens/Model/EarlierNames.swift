import Foundation

/// The only place in the app's source that spells names from before the apps were renamed. Each one is something
/// already saved on a Mac, or what another installed app calls itself, so it has to match letter for letter: writing
/// it the new way would lose a library, saved keys, or the app's permissions. None of them is shown as the app's own name.
enum EarlierNames {
    /// The app's name before Innovation Screens: its library folder in Documents, its recordings folder in Movies,
    /// and the app file that `NewName` renames.
    static let screens = "Churchfront Screens"
    /// The installed app's bundle ID (Resources/Info.plist). Settings are stored under it, macOS ties the camera,
    /// microphone and local network permissions to it, and the updater in every installed copy before `newBundleID`
    /// was accepted refuses a download that has any other.
    static let bundleID = "com.churchfront.cuescreens"
    static let firstBundleID = "com.churchfront.cuescreen"
    /// The bundle ID a later build can move to, once every installed copy has an updater that accepts it.
    static let newBundleID = "org.innovationlife.screens"
    /// The connector as Claude lists it when it was added before the rename.
    static let connector = "churchfront-screens"

    // Other apps this one can work with when they are installed: what those apps call themselves and their folders.
    static let cuesBundleID = "com.churchfront.cuestack"
    static let lightsBundleID = "com.churchfront.cuelights"
    static let frameShareFolder = "Churchfront Frame Share"
    static let tracksFolder = "Churchfront Director"
}
