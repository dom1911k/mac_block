import Foundation
import Darwin
import IntentCore

/// `intentmoded --self-test`: a quick check that this build works on this Mac. Run when building, when installing,
/// and before an update takes over.
enum SelfTest {
    static func main() -> Int32 {
        print("intentmoded \(BuildInfo.version) self-test")
        func fail(_ m: String) -> Int32 { print("SELF-TEST FAILED: \(m)"); return 1 }

        let q = DNSMessage.makeQuery(id: 0x1234, name: "api.claude.ai", qtype: DNSMessage.typeA)
        guard let parsed = DNSMessage.parseQuestion(q), parsed.name == "api.claude.ai" else { return fail("reading a name lookup") }
        let nx = DNSMessage.makeResponse(query: q, question: parsed, rcode: DNSMessage.rcodeNXDomain)
        guard DNSMessage.rcode(nx) == 3 else { return fail("answering a name lookup") }

        // A new guard: closed, one tap opens a door, and only that. "I need this now" always works.
        var gate = Gate(nil, now: Moment(Int(Date().timeIntervalSince1970)), tz: systemTimeZone())
        func reach(_ name: String) -> Bool { gate.access.site(name, filter: { _ in false }) == .allowed }
        guard !reach("mail.google.com"), gate.open("mail").ok, reach("mail.google.com"), !reach("reddit.com") else { return fail("the door Mail") }
        guard gate.open("urgent").ok, reach("example.com"), !reach("reddit.com") else { return fail("I need this now") }

        // An update has to understand what the installed version remembers.
        if getuid() == 0, let data = try? Data(contentsOf: URL(fileURLWithPath: Paths.guardFile)) {
            guard (try? JSONDecoder().decode(GateState.self, from: data)) != nil else { return fail("reading the saved state") }
        }
        if getuid() == 0 {
            // -n: only read, nothing is loaded.
            let r = run("/sbin/pfctl", ["-n", "-a", Paths.pfAnchor, "-f", "-"], input: PFRules.anchor(restrictUpstreamToRoot: true))
            guard r.ok else { return fail("the firewall doesn't accept the rules:\n\(r.err)") }
        }
        print("SELF-TEST OK")
        return 0
    }
}
