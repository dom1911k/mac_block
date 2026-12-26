import Foundation

/// Every place on the disk.
public enum Paths {
    public static let base = "/Library/Application Support/IntentMode"

    /// Everything the guard remembers, and the last good copy. Only root can read it.
    public static var guardFile: String { base + "/guard.json" }
    public static var guardLastGood: String { base + "/guard.lastgood.json" }
    /// The Mac's own history, for "This week".
    public static var history: String { base + "/history.jsonl" }
    public static var updateState: String { base + "/update-state.json" }
    public static var versions: String { base + "/versions" }
    public static var current: String { base + "/current" }
    public static var staging: String { base + "/staging" }
    public static var blocklists: String { base + "/blocklists" }
    public static var log: String { base + "/daemon.log" }
    public static var guardLog: String { base + "/guard.log" }
    public static var dnsBackup: String { base + "/dns-backup.txt" }
    public static var pfToken: String { base + "/pf-token.txt" }
    public static var updatePublicKey: String { base + "/update_pubkey.b64" }
    public static var health: String { base + "/health" }

    /// Removes everything. The same script is the one line for Recovery Mode.
    public static let remover = "/Users/Shared/intentoff"
    public static let sudoRule = "/etc/sudoers.d/zz-intentmode-lockdown"
    public static let chromeSettings = "/Library/Managed Preferences/com.google.Chrome.plist"

    /// The 20-minute test starts everything from its own folder, so nothing starts again after a restart.
    public static var testModeFile: String { base + "/test-mode.json" }
    public static var agentPlistInUse: String {
        FileManager.default.fileExists(atPath: agentPlist) ? agentPlist : base + "/launchd/com.intentmode.screen.plist"
    }

    public static let socket = "/var/run/intentmode.sock"

    /// Child of Apple's "com.apple/*" anchor, so no edit to /etc/pf.conf is needed.
    /// The "000." prefix makes it sort before Apple's own sub-anchors.
    public static let pfAnchor = "com.apple/000.intentmode"
    public static let pfTable = "im_allow"

    public static let daemonLabel = "com.intentmode.daemon"
    public static let agentLabel = "com.intentmode.screen"
    public static let daemonPlist = "/Library/LaunchDaemons/com.intentmode.daemon.plist"
    public static let agentPlist = "/Library/LaunchAgents/com.intentmode.screen.plist"
    public static let screenBundleID = "com.intentmode.screen"
}

/// Only during the 20-minute test. When `endsAt` passes, everything removes itself.
public struct TestMode: Codable {
    public var endsAt: Double

    /// An installed Intent Mode ignores the test switch.
    public static func load() -> TestMode? {
        guard !FileManager.default.fileExists(atPath: Paths.daemonPlist),
              let d = try? Data(contentsOf: URL(fileURLWithPath: Paths.testModeFile)) else { return nil }
        return try? JSONDecoder().decode(TestMode.self, from: d)
    }
}

public enum FileUtil {
    /// Writes a temporary file first, so the old one stays whole when something goes wrong.
    public static func writeAtomically(_ data: Data, to path: String, mode: Int = 0o644) throws {
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
    }
}
