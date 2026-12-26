import Foundation
import IntentCore

/// Updates come from the releases of the public repository and have to be signed with the owner's key.
/// A new version is checked, tried and put next to the old one. One click switches over. If it doesn't start
/// properly within 2 minutes, intentguard goes back by itself.
final class Updater {
    struct Ready { let version: String, changelog: String }

    private static let latest = "https://api.github.com/repos/dom1911k/mac_block/releases/latest"
    private let q = DispatchQueue(label: "intentmode.update")
    private var lastLook = Date.distantPast
    private var looking = false

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String, browser_download_url: String }
        let tag_name: String, assets: [Asset]
    }

    /// Asks GitHub every 6 hours, while Claude or Maintenance is open. Called on the daemon's queue.
    func look(found: @escaping (Ready) -> Void) {
        guard !looking, Date().timeIntervalSince(lastLook) > 6 * 3600 else { return }
        looking = true
        q.async {
            defer { self.looking = false }
            guard let data = Download.get(Self.latest, timeout: 20) else { return }
            self.lastLook = Date()
            guard let release = try? JSONDecoder().decode(Release.self, from: data) else { return }
            let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
            guard VersionCompare.isNewer(version, than: BuildInfo.version),
                  let asset = release.assets.first(where: { $0.name.hasSuffix(".tar.gz") }),
                  let package = Download.get(asset.browser_download_url, timeout: 300) else { return }
            let file = Paths.base + "/update.tar.gz"
            defer { try? FileManager.default.removeItem(atPath: file) }
            do {
                try FileUtil.writeAtomically(package, to: file, mode: 0o600)
                let ready = try self.stage(path: file)
                Log.info("version \(ready.version) is ready")
                found(ready)
            } catch { Log.error("the update \(version) was refused: \(error)") }
        }
    }

    /// Checks a package and puts it next to the other versions, without switching to it.
    func stage(path src: String) throws -> Ready {
        let fm = FileManager.default
        let pub = try PackageTool.loadKey(Paths.updatePublicKey)
        // Copied to a place only root can write to, so the files can't change while they are checked.
        let stage = Paths.staging + "/" + UUID().uuidString
        try fm.createDirectory(atPath: stage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(atPath: stage) }
        let unpacked = run("/usr/bin/tar", ["-xzf", src, "-C", stage], timeout: 120)
        guard unpacked.ok else { throw IntentError("could not unpack it: \(unpacked.err)") }
        let tops = try fm.contentsOfDirectory(atPath: stage).filter { !$0.hasPrefix(".") }
        guard tops.count == 1 else { throw IntentError("the file has to contain exactly one folder") }
        let pkg = stage + "/" + tops[0]
        run("/usr/sbin/chown", ["-R", "root:wheel", stage])
        run("/bin/chmod", ["-R", "go-w", stage])

        let manifest = try PackageTool.verify(root: pkg, publicKey: pub)
        let version = manifest.version
        guard VersionCompare.isNewer(version, than: BuildInfo.version) else { throw IntentError("version \(version) isn't newer than \(BuildInfo.version)") }
        let test = run(pkg + "/bin/intentmoded", ["--self-test"], timeout: 60)
        guard test.ok else { throw IntentError("the new version failed its self-test: \(test.out)\(test.err)") }

        let dest = Paths.versions + "/" + version
        if fm.fileExists(atPath: dest) { try fm.removeItem(atPath: dest) }
        try fm.moveItem(atPath: pkg, toPath: dest)
        return Ready(version: version, changelog: manifest.changelog)
    }

    /// Switches over. The caller restarts the daemon.
    func activate(_ u: Ready) throws {
        guard Self.isInstalled(u.version) else { throw IntentError("version \(u.version) isn't there any more") }
        var st = UpdateState.load() ?? UpdateState(current: BuildInfo.version, knownGood: [BuildInfo.version])
        st.previous = BuildInfo.version
        st.current = u.version
        st.pending = u.version
        st.pendingSince = Date().timeIntervalSince1970
        try st.save()
        try UpdateState.pointCurrent(to: u.version)
        Log.info("update \(BuildInfo.version) → \(u.version)")
    }

    /// Back to the last version that worked. Only right after an update, never twice in a row.
    func goBack() throws -> String {
        guard var st = UpdateState.load(), st.previous != nil else { throw IntentError("there was no update") }
        guard let target = st.knownGood.reversed().first(where: { $0 != BuildInfo.version && Self.isInstalled($0) && BuildInfo.canGoBack(to: $0) })
        else { throw IntentError("no older version is installed") }
        st.knownGood.removeAll { $0 == BuildInfo.version }
        st.previous = nil
        st.pending = nil
        st.current = target
        try st.save()
        try UpdateState.pointCurrent(to: target)
        return target
    }

    private static func isInstalled(_ v: String) -> Bool { FileManager.default.fileExists(atPath: Paths.versions + "/\(v)/bin/intentmoded") }

    /// Keeps this version, the one before it and the last three that worked.
    func prune() {
        guard let st = UpdateState.load() else { return }
        let keep = Set(st.knownGood.suffix(3) + [BuildInfo.version, st.current] + [st.pending, st.previous].compactMap { $0 })
        for v in (try? FileManager.default.contentsOfDirectory(atPath: Paths.versions)) ?? [] where !keep.contains(v) {
            Log.info("removing the old version \(v)")
            try? FileManager.default.removeItem(atPath: Paths.versions + "/" + v)
        }
    }
}
