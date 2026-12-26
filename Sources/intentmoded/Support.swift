import Foundation
import Darwin
import IOKit
import IOKit.pwr_mgt
import IntentCore

/// Seconds since the last keyboard/mouse/trackpad input (system-wide), from IOHIDSystem.
func systemIdleSeconds() -> Double? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard let prop = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() else { return nil }
    if let n = prop as? NSNumber { return n.doubleValue / 1_000_000_000 }
    if let d = prop as? Data, d.count >= 8 {
        let ns = d.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        return Double(ns) / 1_000_000_000
    }
    return nil
}

/// A video or a call: something on screen keeps the display awake. Which program doesn't matter and isn't recorded.
func displayIsKeptAwake() -> Bool {
    var status: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess, let d = status?.takeRetainedValue() as? [String: Any] else { return false }
    return (d[kIOPMAssertPreventUserIdleDisplaySleep as String] as? Int ?? 0) > 0
}

/// Read from the system every time, because a long-running program would keep the old time zone after a flight.
func systemTimeZone() -> TimeZone {
    var buf = [CChar](repeating: 0, count: 1024)
    let n = readlink("/etc/localtime", &buf, buf.count - 1)
    if n > 0, let r = String(cString: buf).components(separatedBy: "/zoneinfo/").last, let tz = TimeZone(identifier: r) { return tz }
    return .current
}

// MARK: - Logging

enum Log {
    private static let q = DispatchQueue(label: "intentmode.log")
    private static let fmt: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static var path = Paths.log
    static let toStderr = isatty(2) != 0

    static func info(_ m: String) { write("INFO", m) }
    static func warn(_ m: String) { write("WARN", m) }
    static func error(_ m: String) { write("ERROR", m) }

    private static func write(_ level: String, _ msg: String) {
        let line = "\(fmt.string(from: Date())) [\(level)] \(msg)\n"
        if toStderr { FileHandle.standardError.write(Data(line.utf8)) }
        q.async {
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int, size > 5_000_000 {
                try? fm.removeItem(atPath: path + ".1")
                try? fm.moveItem(atPath: path, toPath: path + ".1")
            }
            if !fm.fileExists(atPath: path) { fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o644]) }
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            }
        }
    }
}

// MARK: - Running commands

struct ShellResult {
    let status: Int32
    let out: String
    let err: String
    var ok: Bool { status == 0 }
}

/// Runs a program (no shell involved) and collects its output.
@discardableResult
func run(_ path: String, _ args: [String], input: String? = nil, timeout: TimeInterval = 30) -> ShellResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let outPipe = Pipe(), errPipe = Pipe()
    p.standardOutput = outPipe
    p.standardError = errPipe
    let inPipe = input != nil ? Pipe() : nil
    p.standardInput = inPipe ?? FileHandle.nullDevice
    do { try p.run() } catch {
        return ShellResult(status: -1, out: "", err: "could not start \(path): \(error)")
    }
    if let inPipe, let input {
        inPipe.fileHandleForWriting.write(Data(input.utf8))
        try? inPipe.fileHandleForWriting.close()
    }
    var errData = Data()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    p.waitUntilExit()
    killer.cancel()
    return ShellResult(status: p.terminationStatus,
                       out: String(decoding: outData, as: UTF8.self),
                       err: String(decoding: errData, as: UTF8.self))
}

/// Starts a program in its own session so it survives the daemon being stopped (used for removing).
func spawnDetached(_ path: String, _ args: [String]) -> Bool {
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
    var pid: pid_t = 0
    let argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    let r = posix_spawn(&pid, path, nil, &attr, argv, environ)
    return r == 0
}

/// Clears macOS's DNS cache so old answers don't linger.
func flushDNSCache() {
    run("/usr/bin/dscacheutil", ["-flushcache"])
    run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
}

func consoleUID() -> uid_t? {
    var st = stat()
    guard stat("/dev/console", &st) == 0, st.st_uid != 0 else { return nil }
    return st.st_uid
}

func userName(_ uid: uid_t) -> String? {
    guard let pw = getpwuid(uid) else { return nil }
    return String(cString: pw.pointee.pw_name)
}

/// Makes sure the intent screen agent is loaded and running for a GUI user.
func ensureScreenAgent(uid: uid_t) {
    let domain = "gui/\(uid)"
    run("/bin/launchctl", ["enable", "\(domain)/\(Paths.agentLabel)"])
    run("/bin/launchctl", ["bootstrap", domain, Paths.agentPlistInUse])   // fails harmlessly if already loaded
    run("/bin/launchctl", ["kickstart", "\(domain)/\(Paths.agentLabel)"])
}

// MARK: - Files only root can read

/// Everything the guard remembers. The file before the last one is kept, in case the newest can't be read.
enum StateFile {
    static func load() -> GateState? {
        let fm = FileManager.default
        for path in [Paths.guardFile, Paths.guardLastGood] where fm.fileExists(atPath: path) {
            do { return try JSONDecoder().decode(GateState.self, from: Data(contentsOf: URL(fileURLWithPath: path))) } catch {
                Log.error("can't read \((path as NSString).lastPathComponent): \(error)")
                try? fm.removeItem(atPath: path + ".damaged")
                try? fm.moveItem(atPath: path, toPath: path + ".damaged")
            }
        }
        return nil
    }
    static func save(_ s: GateState) {
        do {
            let data = try JSONEncoder().encode(s)
            rename(Paths.guardFile, Paths.guardLastGood)
            try FileUtil.writeAtomically(data, to: Paths.guardFile, mode: 0o600)
        } catch { Log.error("could not save: \(error)") }
    }
}

/// One line per event, only ever added to.
enum HistoryFile {
    static func add(_ events: [Event]) {
        let lines = events.compactMap { try? JSONEncoder().encode($0) }.map { $0 + Data("\n".utf8) }.reduce(Data(), +)
        let fm = FileManager.default
        if !fm.fileExists(atPath: Paths.history) { fm.createFile(atPath: Paths.history, contents: nil, attributes: [.posixPermissions: 0o600]) }
        guard let h = FileHandle(forWritingAtPath: Paths.history) else { return }
        h.seekToEndOfFile()
        h.write(lines)
        try? h.close()
    }
    static func text() -> String { (try? String(contentsOfFile: Paths.history, encoding: .utf8)) ?? "" }
}

/// While lock-down is on, `sudo` does nothing for this account.
enum SudoRule {
    static var exists: Bool { FileManager.default.fileExists(atPath: Paths.sudoRule) }
    static func install(for user: String) -> Bool {
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return false }
        let tmp = Paths.base + "/sudo-rule.tmp"
        let rule = "# Intent Mode lock-down. Removed when lock-down ends.\n\(user) ALL=(ALL) !ALL\n"
        guard (try? FileUtil.writeAtomically(Data(rule.utf8), to: tmp, mode: 0o440)) != nil,
              run("/usr/sbin/visudo", ["-cf", tmp]).ok else {
            Log.error("the sudo rule was refused by visudo")
            try? FileManager.default.removeItem(atPath: tmp)
            return false
        }
        run("/usr/sbin/chown", ["root:wheel", tmp])
        return rename(tmp, Paths.sudoRule) == 0
    }
    static func remove() { try? FileManager.default.removeItem(atPath: Paths.sudoRule) }
}
