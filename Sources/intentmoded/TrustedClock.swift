import Foundation
import Darwin
import IntentCore

/// Time that ignores changes to the Mac's clock. The rule itself is `trustedNow` in the shared rules.
/// Corrected from time.apple.com every 10 minutes; without a connection it just keeps counting, also during sleep.
final class TrustedClock {
    private let lock = NSLock()
    private var last: Anchor?
    private let boot: String
    private(set) var synced = false

    init(_ saved: Anchor?) {
        last = saved
        var size = 0
        sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("kern.bootsessionuuid", &buf, &size, nil, 0)
        boot = String(cString: buf)
        last = anchor
    }

    private static func elapsed() -> Int { Int(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000_000) }

    func now() -> Moment {
        lock.lock(); defer { lock.unlock() }
        return trustedNow(anchor: last, elapsed_s: Self.elapsed(), boot: boot, device_clock: Moment(Int(Date().timeIntervalSince1970)))
    }
    /// Saved regularly, so a restart never brings back an earlier time.
    var anchor: Anchor { Anchor(time: now(), elapsed_s: Self.elapsed(), boot: boot) }

    /// Takes up to a few seconds, so not on the daemon's queue.
    func syncWithNetwork() {
        guard let net = Self.networkTime() else { return }
        let a = Anchor(time: net, elapsed_s: Self.elapsed(), boot: boot)
        let off = net - now()
        lock.lock(); last = a; synced = true; lock.unlock()
        if abs(off) > 5 { Log.info("clock corrected by \(off) s from the network") }
    }

    /// Asks time.apple.com directly, whatever door is open.
    private static func networkTime() -> Moment? {
        let q = DNSMessage.makeQuery(id: UInt16.random(in: 1...0xFFFE), name: "time.apple.com", qtype: DNSMessage.typeA)
        guard let r = Upstream.query(q, timeout: 2),
              let ip = DNSMessage.addresses(in: r).first(where: { !$0.ip.contains(":") })?.ip else { return nil }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        Sock.setTimeout(fd, 3)
        guard (Sock.withAddress(ip, port: 123) { connect(fd, $0, $1) } ?? -1) == 0 else { return nil }
        var packet = [UInt8](repeating: 0, count: 48)
        packet[0] = 0x1B   // SNTP version 3, client
        guard send(fd, packet, 48, 0) == 48 else { return nil }
        var buf = [UInt8](repeating: 0, count: 48)
        guard recv(fd, &buf, 48, 0) >= 48 else { return nil }
        let seconds = UInt32(buf[40]) << 24 | UInt32(buf[41]) << 16 | UInt32(buf[42]) << 8 | UInt32(buf[43])
        // Seconds since 1900. Anything before 2026 is not an answer.
        let unix = Int(seconds) - 2_208_988_800
        return unix > 1_767_225_600 ? Moment(unix) : nil
    }
}
