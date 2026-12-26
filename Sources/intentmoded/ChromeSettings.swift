import Foundation
import IntentCore

/// Chrome's settings, in the place where a company would put them. macOS may clear that folder at a restart,
/// so the daemon looks after it all the time. No profile has to be installed by hand.
enum ChromeSettings {
    static func enforce(_ settings: [String: Any]) {
        let wanted = settings as NSDictionary
        if let now = NSDictionary(contentsOfFile: Paths.chromeSettings), now.isEqual(wanted) { return }
        do {
            try FileManager.default.createDirectory(atPath: (Paths.chromeSettings as NSString).deletingLastPathComponent,
                                                    withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
            let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
            try FileUtil.writeAtomically(data, to: Paths.chromeSettings)
            forgetCached()
            Log.info("Chrome settings written")
        } catch { Log.error("could not write Chrome's settings: \(error)") }
    }
    static func remove() {
        guard FileManager.default.fileExists(atPath: Paths.chromeSettings) else { return }
        try? FileManager.default.removeItem(atPath: Paths.chromeSettings)
        forgetCached()
        Log.info("Chrome settings removed")
    }
    /// macOS keeps settings in memory. This small service starts again by itself.
    private static func forgetCached() { run("/usr/bin/killall", ["cfprefsd"]) }
}
