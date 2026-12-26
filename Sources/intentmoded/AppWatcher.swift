import Foundation
import Darwin
import Security
import IntentCore

/// Quits every program that isn't open now. It looks twice a second, and at once when the screen reports a start.
/// Only programs with a window count, and only those of the person at the Mac. Command-line tools are left alone.
final class AppWatcher {
    private enum Decision: Equatable { case allow, screen, quit(String) }
    private struct Entry { let start: UInt64; let decision: Decision; let bundle: String }

    private let q = DispatchQueue(label: "intentmode.apps")
    private var access: Access
    private var cache: [pid_t: Entry] = [:]
    private var bundles: [String: (id: String, window: Bool, file: String)] = [:]
    /// Programs that were open once may stay, without internet, so that closing a door never costs any work.
    private var mayStay: [pid_t: UInt64] = [:]
    private var asked: [pid_t: (start: UInt64, at: Date)] = [:]
    private var lastScreenSeen = Date()
    private var screenStarts: [(pid: pid_t, at: Date)] = []
    private var timer: DispatchSourceTimer?
    private var scans = 0

    /// The screen started 6 times within 2 minutes.
    var onScreenCrashLoop: (() -> Void)?
    /// A program was closed: its ID, its name and why.
    var onClosed: ((String, String, Access.App) -> Void)?

    private static let systemPaths = [
        "/System/Library/", "/System/Applications/", "/Library/Apple/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/",
        "/System/iOSSupport/", "/System/Volumes/Preboot/Cryptexes/",
    ]
    private static let chromeTeam = "EQHXZ8M8AV"
    /// With these, Chrome would look names up elsewhere or load any extension.
    private static let chromeFlags = [
        "--host-resolver-rules", "--proxy-server", "--proxy-pac-url", "--proxy-auto-detect", "--load-extension", "--disable-extensions-except",
    ]
    private static let grace: TimeInterval = 5

    init(_ access: Access) { self.access = access }

    func set(_ a: Access) {
        q.async {
            self.access = a
            self.cache.removeAll()
            self.scan()
        }
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now(), repeating: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.scan() }
        t.resume()
        timer = t
    }

    func hint(pid: pid_t) {
        q.async {
            self.cache[pid] = nil
            self.scan()
        }
    }

    // MARK: looking

    private func scan() {
        scans += 1
        if scans % 1200 == 0 { bundles.removeAll() }   // every 10 minutes, in case a program was updated
        guard let uid = consoleUID() else { return }

        var alive = Set<pid_t>()
        var screenRuns = false
        for pid in allPids() where pid > 1 {
            guard let info = bsdInfo(pid), info.pbi_uid == uid else { continue }
            alive.insert(pid)
            let start = info.pbi_start_tvsec &* 1_000_000 &+ info.pbi_start_tvusec
            let entry: Entry
            if let e = cache[pid], e.start == start { entry = e } else {
                entry = evaluate(pid: pid, start: start)
                cache[pid] = entry
                if case .quit(let why) = entry.decision { Log.info("quitting \(entry.bundle): \(why)") }
            }
            switch entry.decision {
            case .allow: break
            case .quit: quit(pid, start)
            case .screen:
                screenRuns = true
                if !screenStarts.contains(where: { $0.pid == pid }) { screenStarted(pid) }
            }
        }
        cache = cache.filter { alive.contains($0.key) }
        asked = asked.filter { alive.contains($0.key) }
        mayStay = mayStay.filter { alive.contains($0.key) }

        if screenRuns { lastScreenSeen = Date() } else if Date().timeIntervalSince(lastScreenSeen) > 15 {
            lastScreenSeen = Date()
            Log.warn("the screen isn't running; starting it again")
            DispatchQueue.global().async { ensureScreenAgent(uid: uid) }
        }
    }

    private func screenStarted(_ pid: pid_t) {
        screenStarts.append((pid, Date()))
        screenStarts.removeAll { Date().timeIntervalSince($0.at) > 120 }
        if screenStarts.count >= 6 {
            Log.error("the screen keeps crashing")
            screenStarts.removeAll()
            onScreenCrashLoop?()
        }
    }

    /// Asks first, and insists after 5 seconds.
    private func quit(_ pid: pid_t, _ start: UInt64) {
        if let a = asked[pid], a.start == start {
            if Date().timeIntervalSince(a.at) > Self.grace { kill(pid, SIGKILL) }
        } else {
            kill(pid, SIGTERM)
            asked[pid] = (start, Date())
        }
    }

    private func evaluate(pid: pid_t, start: UInt64) -> Entry {
        guard let path = pidPath(pid), let bundle = outerBundle(path), let own = program(path) else {
            return Entry(start: start, decision: .allow, bundle: "")
        }
        let name = String((bundle as NSString).lastPathComponent.dropLast(4))
        // A program inside another one counts as the outer one, if it has a window at all.
        let outer = bundleInfo(bundle)
        if own != bundle && !bundleInfo(own).window { return Entry(start: start, decision: .allow, bundle: outer.id) }
        // iPhone and iPad programs have nothing but another folder in the outer one.
        let info = outer.id.isEmpty ? bundleInfo(own) : outer, id = info.id.isEmpty ? name : info.id
        func entry(_ d: Decision) -> Entry { Entry(start: start, decision: d, bundle: id) }

        if id == Paths.screenBundleID && bundle.hasPrefix(Paths.base + "/") { return entry(.screen) }
        let app = access.app(id, system: Self.systemPaths.contains { bundle.hasPrefix($0) }, window: info.window)
        switch app {
        case .allowed, .whileOpen:
            if id == SiteLists.chrome && access.mode != .off {
                guard signedBy(Self.chromeTeam, pid: pid) else { return entry(.quit("not signed by Google")) }
                if path.hasPrefix(bundle + "/Contents/MacOS/"), let flag = forbiddenFlag(pid) { return entry(.quit("started with \(flag)")) }
            } else { mayStay[pid] = start }
            return entry(.allow)
        case .unknown where mayStay[pid] == start:
            return entry(.allow)
        case .chromeWithoutDoor:
            return entry(.quit("no door is open"))
        case .closed, .unknown, .maintenance:
            onClosed?(id, name, app)
            return entry(.quit("not open now"))
        }
    }

    // MARK: about a program

    private func allPids() -> [pid_t] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 128)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return got > 0 ? Array(pids.prefix(Int(got))) : []
    }

    private func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private func pidPath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
    }

    /// "/Applications/Google Chrome.app/Contents/Frameworks/…/Helper.app/…" → "/Applications/Google Chrome.app"
    private func outerBundle(_ path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        // Python and the tools inside Xcode are command-line tools, although they live in something like a program.
        if let f = path.range(of: ".framework/"), f.lowerBound < r.lowerBound { return nil }
        if path.contains(".app/Contents/Developer/") { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// The program whose main file this is. Widgets, helpers and services run by themselves all the time,
    /// also those of programs that aren't open, so they don't count.
    private func program(_ path: String) -> String? {
        guard let r = path.range(of: ".app/", options: .backwards) else { return nil }
        let bundle = String(path[..<r.lowerBound]) + ".app"
        let file = path[r.upperBound...].replacingOccurrences(of: "Contents/MacOS/", with: "", options: .anchored)
        let main = bundleInfo(bundle).file
        return file.contains("/") || (!main.isEmpty && main != file) ? nil : bundle
    }

    private func bundleInfo(_ bundle: String) -> (id: String, window: Bool, file: String) {
        if let known = bundles[bundle] { return known }
        let plist = NSDictionary(contentsOfFile: bundle + "/Contents/Info.plist") ?? NSDictionary(contentsOfFile: bundle + "/Info.plist")
        // Written as true, 1 or "1", depending on the program.
        func on(_ key: String) -> Bool { (plist?[key] as? NSNumber)?.boolValue ?? (plist?[key] as? NSString)?.boolValue ?? false }
        let info = (id: plist?["CFBundleIdentifier"] as? String ?? "", window: !on("LSUIElement") && !on("LSBackgroundOnly"),
                    file: plist?["CFBundleExecutable"] as? String ?? "")
        bundles[bundle] = info
        return info
    }

    private func signedBy(_ team: String, pid: pid_t) -> Bool {
        var code: SecCode?, requirement: SecRequirement?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private func forbiddenFlag(_ pid: pid_t) -> String? {
        let args = arguments(pid)
        return Self.chromeFlags.first { f in args.contains { $0 == f || $0.hasPrefix(f + "=") } }
    }

    private func arguments(_ pid: pid_t) -> [String] {
        var argmax: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var mibMax: [Int32] = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&mibMax, 2, &argmax, &size, nil, 0) == 0, argmax > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: Int(argmax))
        var len = buf.count
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&mib, 3, &buf, &len, nil, 0) == 0, len > 4 else { return [] }
        let argc = Int(buf[0]) | Int(buf[1]) << 8 | Int(buf[2]) << 16 | Int(buf[3]) << 24
        var i = 4
        while i < len && buf[i] != 0 { i += 1 }   // the program's path
        while i < len && buf[i] == 0 { i += 1 }
        var args: [String] = []
        while args.count < argc && i < len {
            let s = i
            while i < len && buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[s..<i], as: UTF8.self))
            i += 1
        }
        return args
    }
}
