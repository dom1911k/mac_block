import Foundation
import XCTest
@testable import KekkaiRules

typealias Obj = [String: Any]

/// Runs every shared case of contract/cases. The adapters only translate between JSON and Swift.
final class ContractTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("contract")
    static func json(_ path: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(path))) }

    // MARK: reading the input

    struct Input {
        let raw: Obj
        func has(_ k: String) -> Bool { raw[k] != nil && !(raw[k] is NSNull) }
        func val<T: Decodable>(_ k: String, _ type: T.Type = T.self) -> T { try! decode(raw[k]!, T.self) }
        func opt<T: Decodable>(_ k: String, _ type: T.Type = T.self) -> T? { has(k) ? val(k) : nil }
        var now: Moment { val("now") }
        var today: String { val("today") }
        var tz: TimeZone { TimeZone(identifier: val("tz"))! }
        var rules: Rules { has("rules") ? val("rules") : .defaults }
        var known: Known { val("known") }
        var ask: Ask {
            Ask(now: now, today: today, tz: tz, device: val("device"), online: val("online"), known: known, rules: rules,
                door: val("door"), category: val("category"), text: opt("text"), plan: opt("plan"), place: opt("place"))
        }
    }

    static func decode<T: Decodable>(_ v: Any, _ type: T.Type) throws -> T {
        try JSONDecoder().decode([T].self, from: JSONSerialization.data(withJSONObject: [v]))[0]
    }
    static func encode<T: Encodable>(_ v: T?) -> Any {
        guard let v else { return NSNull() }
        return (try! JSONSerialization.jsonObject(with: JSONEncoder().encode([v])) as! [Any])[0]
    }

    static let defaults = try! json("cases/defaults.json") as! Obj

    /// Cases leave out what doesn't matter for them. This fills it in, as described in contract/README.md.
    static func fill(_ input: Obj) -> Obj {
        func session(_ s: Obj) -> Obj { (defaults["session"] as! Obj).merging(s) { $1 } }
        func file(_ f: Obj, _ device: String) -> Obj {
            var out = (defaults["file"] as! Obj)
            if device == "phone" { out.merge(defaults["phone_file"] as! Obj) { $1 } }
            out["device"] = device
            out.merge(f) { $1 }
            out["sessions"] = (out["sessions"] as! [Obj]).map(session)
            return out
        }
        var out = input
        for (k, v) in input {
            switch k {
            case "known", "drive": if let d = v as? [String: Obj] { out[k] = Dictionary(uniqueKeysWithValues: d.map { ($0.key, file($0.value, $0.key)) }) }
            case "copy", "incoming", "local": if let f = v as? Obj { out[k] = file(f, f["device"] as! String) }
            case "session": out[k] = session(v as! Obj)
            case "sessions": out[k] = (v as! [Obj]).map(session)
            default: break
            }
        }
        return out
    }

    // MARK: every function

    struct RulesOut: Encodable { var active: Rules, pending: [Pending] }
    struct WantedOut: Encodable { var wanted: Rules, log: [Logged] }
    struct NotesOut: Encodable { var notes: [Note], notes_done: [String] }

    static let functions: [String: (Input) -> Any] = [
        "dayOf": { encode(dayOf(now: $0.now, tz: $0.tz)) },
        "dayStart": { encode(dayStart(date: $0.val("date"), tz: $0.tz)) },
        "localTime": { encode(localTime(date: $0.val("date"), time: $0.val("time"), tz: $0.tz)) },
        "currentDay": { encode(currentDay(own: $0.opt("own"), phone: $0.opt("phone"), tz: $0.tz, now: $0.now)) },
        "trustedNow": { encode(trustedNow(anchor: $0.opt("anchor"), elapsed_s: $0.val("elapsed_s"), boot: $0.val("boot"), device_clock: $0.val("device_clock"))) },
        "wantedRules": { let r = wantedRules(policy: $0.opt("policy")); return encode(WantedOut(wanted: r.wanted, log: r.log)) },
        "applyRules": {
            let r = applyRules(active: $0.opt("active"), pending: $0.val("pending"), wanted: $0.val("wanted"), waits: $0.val("waits"), now: $0.now)
            return encode(RulesOut(active: r.active, pending: r.pending))
        },
        "accept": { encode(accept(copy: $0.opt("copy"), incoming: $0.opt("incoming"))) },
        "nextSeq": { encode(nextSeq(last: $0.val("last"), seen: $0.val("seen"), google_time: $0.opt("google_time"), device_clock: $0.val("device_clock"))) },
        "restore": {
            encode(restore(device: $0.val("device"), sync: $0.val("sync"), drive: $0.opt("drive"), local: $0.opt("local"), today: $0.today, now: $0.now, guard_version: $0.val("guard_version")))
        },
        "prune": { encode(prune(sessions: $0.val("sessions"), today: $0.today)) },
        "openNotes": { encode(openNotes(known: $0.known)) },
        "tidyNotes": { let r = tidyNotes(known: $0.known, device: $0.val("device")); return encode(NotesOut(notes: r.notes, notes_done: r.notes_done)) },
        "nextRead": { encode(nextRead(in_use: $0.val("in_use"), busy: $0.val("busy"))) },
        "checkOf": { encode(checkOf(text: $0.val("text"))) },
        "missingFiles": { encode(missingFiles(device: $0.val("device"), known: $0.known, found: $0.val("found"), today: $0.today)) },
        "eveningSitAt": { encode(eveningSitAt(activity: $0.val("activity"), today: $0.today, tz: $0.tz, rules: $0.rules)) },
        "tappedSitAt": { encode(tappedSitAt(tapped_at: $0.val("tapped_at"), today: $0.today, tz: $0.tz, rules: $0.rules)) },
        "counts": { encode(counts(visible: $0.val("visible"), in_use: $0.val("in_use"), playing: $0.val("playing"))) },
        "beat": { encode(beat(session: $0.val("session"), seconds: $0.val("seconds"), now: $0.now)) },
        "sortApp": { encode(sortApp(app: $0.val("app"), system: $0.val("system"), browser: $0.opt("browser"), rules: $0.rules)) },
        "sortSite": { encode(sortSite(site: $0.val("site"), rules: $0.rules)) },
        "mayStay": { encode(mayStay(door: $0.val("door"), chosen: $0.opt("chosen"), place: $0.val("place"), category: $0.val("category"), rules: $0.rules)) },
        "customTab": { encode(customTab(from_payment_app: $0.val("from_payment_app"), site: $0.val("site"), category: $0.val("category"), rules: $0.rules)) },
        "sideDoor": { encode(sideDoor(door: $0.val("door"), category: $0.val("category"), rules: $0.rules)) },
        "mayOpen": { encode(mayOpen($0.ask)) },
        "planProblem": { encode(planProblem(plan: $0.val("plan"), known: $0.known, tz: $0.tz, now: $0.now, rules: $0.rules)) },
        "settleClaim": { encode(settleClaim($0.ask, claimed_at: $0.val("claimed_at"))) },
    ]

    // MARK: comparing: an object lists only the fields that matter, null means empty, lists have to have the same length

    static func fits(_ got: Any, _ want: Any, _ path: String = "") -> String? {
        if want is NSNull { return got is NSNull ? nil : "\(path): \(got) instead of nothing" }
        if let w = want as? Obj {
            guard let g = got as? Obj else { return "\(path): \(got) isn't an object" }
            for (k, v) in w { if let e = fits(g[k] ?? NSNull(), v, path + "." + k) { return e } }
            return nil
        }
        if let w = want as? [Any] {
            guard let g = got as? [Any], g.count == w.count else { return "\(path): \(got) instead of \(want)" }
            for (i, v) in w.enumerated() { if let e = fits(g[i], v, "\(path)[\(i)]") { return e } }
            return nil
        }
        return (got as? NSObject)?.isEqual(want) == true ? nil : "\(path): \(got) instead of \(want)"
    }

    private func runCases(_ file: String) throws -> Int {
        var n = 0
        for group in try Self.json("cases/\(file)") as! [Obj] {
            let name = group["function"] as! String
            guard let f = Self.functions[name] else { XCTFail("no test for \(name)"); continue }
            for c in group["cases"] as! [Obj] {
                let input = (group["base"] as? Obj ?? [:]).merging(c["in"] as! Obj) { $1 }
                var want = c["out"]!
                // The fields of a JSON object have no order in Swift, so this one log is compared by name.
                if name == "wantedRules", var w = want as? Obj {
                    w["log"] = (w["log"] as! [Obj]).sorted { ($0["field"] as! String) < ($1["field"] as! String) }
                    want = w
                }
                if let e = Self.fits(f(Input(raw: Self.fill(input))), want) { XCTFail("\(name), \(c["name"]!): \(e)") }
                n += 1
            }
        }
        return n
    }

    func testTime() throws { XCTAssertGreaterThanOrEqual(try runCases("time.json"), 44) }
    func testDay() throws { XCTAssertGreaterThanOrEqual(try runCases("day.json"), 66) }
    func testRules() throws { XCTAssertGreaterThanOrEqual(try runCases("rules.json"), 26) }
    func testFiles() throws { XCTAssertGreaterThanOrEqual(try runCases("files.json"), 55) }
    func testDoors() throws { XCTAssertGreaterThanOrEqual(try runCases("doors.json"), 235) }

    /// cases/parse.json: an example with some fields replaced and the right check in front.
    func testParse() throws {
        for c in try Self.json("cases/parse.json") as! [Obj] {
            let name = c["device"] as! String
            var f = try Self.json("examples/\(name).json") as! Obj
            f.merge(c["set"] as? Obj ?? [:]) { $1 }
            let rest = String(String(decoding: try JSONSerialization.data(withJSONObject: f, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self).dropFirst())
            let text = "{\"check\":\"\(checkOf(text: rest))\",\(rest)"
            XCTAssertEqual(parseFile(text: text, device: Device(rawValue: name)!) != nil, c["ok"] as! Bool, c["name"] as! String)
        }
    }

    func testAFileThatIsWrittenCanBeRead() throws {
        for d in Device.allCases {
            let f = try JSONDecoder().decode(DeviceFile.self, from: Data(contentsOf: Self.root.appendingPathComponent("examples/\(d.rawValue).json")))
            let text = try writeFile(f)
            XCTAssertEqual(parseFile(text: text, device: d), f)
            XCTAssertNil(parseFile(text: text.replacingOccurrences(of: "2031", with: "2032"), device: d), "changed by hand")
        }
    }

    // MARK: the numbers

    func testTheNumbersAreThoseOfTheContract() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("rules.json"), encoding: .utf8)
        XCTAssertEqual(contractRulesJSON.trimmingCharacters(in: .whitespacesAndNewlines), text.trimmingCharacters(in: .whitespacesAndNewlines),
                       "run scripts/contract.sh after changing contract/")
        let table = try Self.json("rules.json") as! Obj
        XCTAssertEqual(Set((table["rules"] as! Obj).keys), Set(RuleName.allCases.map(\.rawValue)))
        let p = table["protocol"] as! Obj
        XCTAssertEqual(p["day_start"] as? String, ExchangeTimes.dayStart)
        XCTAssertEqual(p["day_least_h"] as? Int, ExchangeTimes.dayLeastH)
        XCTAssertEqual(p["claim_check_s"] as? Int, ExchangeTimes.claimCheckS)
        XCTAssertEqual(p["claim_valid_s"] as? Int, ExchangeTimes.claimValidS)
        XCTAssertEqual(p["beat_s"] as? Int, ExchangeTimes.beatS)
        XCTAssertEqual(p["own_gap_s"] as? Int, ExchangeTimes.ownGapS)
        XCTAssertEqual(p["release_s"] as? Int, ExchangeTimes.releaseS)
        XCTAssertEqual(p["keep_days"] as? Int, ExchangeTimes.keepDays)
    }

    func testDatesOverAWholeCycle() {
        for n in stride(from: -719_000, through: 800_000, by: 37) { XCTAssertEqual(dayNumber(dateString(n)), n) }
        XCTAssertNil(dayNumber("2031-02-29"))
        XCTAssertNil(Moment(iso: "2031-01-07T24:00:00Z"))
        XCTAssertEqual(Moment(iso: "2031-01-07T03:04:05Z")?.description, "2031-01-07T03:04:05Z")
    }

    // MARK: the day boundary in Berlin and Tokyo, and across both clock changes

    func testTheDayBoundary() {
        for id in ["Europe/Berlin", "Asia/Tokyo"] {
            let tz = TimeZone(identifier: id)!
            // An ordinary day, and in Berlin the two nights when the clocks change (30 March and 26 October 2031).
            for d in ["2031-01-07", "2031-03-30", "2031-10-26"] {
                func at(_ t: String) -> String { dayOf(now: localTime(date: d, time: t, tz: tz), tz: tz) }
                XCTAssertEqual(at("00:30"), addDays(d, -1), "\(id) \(d)")
                XCTAssertEqual(at("03:59"), addDays(d, -1), "\(id) \(d)")
                XCTAssertEqual(at("04:00"), d, "\(id) \(d)")
                XCTAssertEqual(at("23:59"), d, "\(id) \(d)")
            }
        }
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        XCTAssertEqual(dayStart(date: "2031-03-30", tz: berlin) - dayStart(date: "2031-03-29", tz: berlin), 23 * 3600)
        XCTAssertEqual(dayStart(date: "2031-10-26", tz: berlin) - dayStart(date: "2031-10-25", tz: berlin), 25 * 3600)
    }
}
