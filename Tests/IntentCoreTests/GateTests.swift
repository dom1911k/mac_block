import Foundation
import XCTest
@testable import IntentCore

let berlin = TimeZone(identifier: "Europe/Berlin")!
func none(_ s: String) -> Bool { false }

/// A pretend Mac: a gate and a clock.
struct Mac {
    var gate: Gate
    var now: Moment
    var tz = berlin
    var idle = 0
    var playing = false

    /// 6 January 2031 is a Monday, 12 January a Sunday.
    init(_ date: String = "2031-01-06", _ time: String = "10:00", tz: TimeZone = berlin) {
        now = localTime(date: date, time: time, tz: tz)
        self.tz = tz
        gate = Gate(nil, now: now, tz: tz)
        gate.tick(now: now, tz: tz, idle: 0, playing: false)
    }
    /// Second by second, as the daemon does it.
    mutating func pass(_ seconds: Int) {
        for _ in 0..<seconds { now = now + 1; gate.tick(now: now, tz: tz, idle: idle, playing: playing) }
    }
    /// One jump: a closed lid, or a restart.
    mutating func jump(_ seconds: Int) { now = now + seconds; gate.tick(now: now, tz: tz, idle: idle, playing: playing) }
    mutating func jump(to date: String, _ time: String) { jump(localTime(date: date, time: time, tz: tz) - now) }
    mutating func restart() {
        let saved = try! JSONDecoder().decode(GateState.self, from: JSONEncoder().encode(gate.s))
        gate = Gate(saved, now: now, tz: tz)
        gate.tick(now: now, tz: tz, idle: idle, playing: playing)
    }

    var status: Status { gate.status() }
    var open: String? { status.open?.door }
    var doors: [String] { status.doors.map(\.id) }
    func site(_ name: String) -> Access.Site { gate.access.site(name, filter: none) }
    func reaches(_ names: String...) -> [String] { names.filter { site($0) == .allowed } }
    func app(_ id: String, system: Bool = false, window: Bool = true) -> Access.App { gate.access.app(id, system: system, window: window) }
}

final class GateTests: XCTestCase {
    private func opens(_ r: IPCResponse, _ m: String = "", line: UInt = #line) { XCTAssertTrue(r.ok, r.message ?? m, line: line) }
    private func refuses(_ r: IPCResponse, line: UInt = #line) { XCTAssertFalse(r.ok, line: line) }

    // MARK: fixed doors

    func testOneTapOpensAFixedDoorAndOnlyItsOwnSites() {
        var mac = Mac()
        XCTAssertEqual(mac.doors, ["claude", "mail", "japanese", "chess"])
        XCTAssertEqual(mac.reaches("claude.ai", "mail.google.com", "jpdb.io", "example.com"), [])
        opens(mac.gate.open("mail"))
        XCTAssertEqual(mac.open, "mail")
        XCTAssertEqual(mac.status.open?.remaining, 30 * 60)
        XCTAssertEqual(mac.reaches("mail.google.com", "calendar.google.com", "docs.google.com", "accounts.google.com", "ci3.googleusercontent.com",
                                   "claude.ai", "www.google.com", "jpdb.io", "reddit.com", "example.com"),
                       ["mail.google.com", "calendar.google.com", "docs.google.com", "accounts.google.com", "ci3.googleusercontent.com"])
        opens(mac.gate.open("japanese"))
        XCTAssertEqual(mac.reaches("jpdb.io", "ankiweb.net", "zoom.us", "meet.google.com", "claude.ai"), ["jpdb.io", "ankiweb.net", "zoom.us", "meet.google.com"])
        XCTAssertEqual(mac.gate.s.file.sessions.map(\.state), [.ended, .open], "opening a door ends the one before")
        opens(mac.gate.end())
        XCTAssertNil(mac.open)
        XCTAssertEqual(mac.reaches("jpdb.io"), [])
    }

    func testAVisitEndsByTheClockAndRenewsWithOneTapInTheLastTwoMinutes() {
        var mac = Mac()
        opens(mac.gate.open("mail"))
        mac.pass(27 * 60)
        XCTAssertNil(mac.status.open?.renewWait)
        refuses(mac.gate.renew())
        mac.pass(61)
        XCTAssertEqual(mac.status.open?.warning, true)
        XCTAssertEqual(mac.status.open?.renewWait, 0)
        let before = mac.gate.access
        opens(mac.gate.renew())
        XCTAssertEqual(mac.gate.access, before, "nothing changes, so no connection is cut")
        XCTAssertEqual(mac.status.open?.remaining, 30 * 60)
        XCTAssertNil(mac.status.open?.launch, "a renewed visit opens no new window")
        mac.pass(30 * 60)
        XCTAssertNil(mac.open)
        XCTAssertNil(mac.status.question)
    }

    func testClaudeCountsOnlyWhileTheMacIsUsed() {
        var mac = Mac()
        opens(mac.gate.open("claude"))
        mac.pass(600)
        XCTAssertEqual(mac.status.open?.remaining, 35 * 60)
        mac.idle = 300
        mac.pass(300)
        XCTAssertEqual(mac.status.open?.remaining, 35 * 60)
        XCTAssertEqual(mac.status.open?.paused, true)
        mac.playing = true
        mac.pass(60)
        XCTAssertEqual(mac.status.open?.remaining, 34 * 60, "a video or call counts as use")
    }

    func testClaudeHasThreeHoursADay() {
        var mac = Mac("2031-01-06", "08:00")
        for i in 0..<4 {
            opens(mac.gate.open("claude"), "\(i)")
            mac.pass(45 * 60)
            XCTAssertNil(mac.open)
        }
        refuses(mac.gate.open("claude"))
        XCTAssertFalse(mac.doors.contains("claude"), "a door that can't open is hidden")
        opens(mac.gate.open("urgent"))
        XCTAssertEqual(mac.reaches("claude.ai"), ["claude.ai"], "I need this now opens it when its meter is empty")
        mac.jump(to: "2031-01-07", "06:30")
        opens(mac.gate.open("claude"))
    }

    func testChessHasAnHourADay() {
        var mac = Mac()
        opens(mac.gate.open("chess"))
        XCTAssertEqual(mac.reaches("chess.com", "lichess.org", "claude.ai"), ["chess.com", "lichess.org"])
        XCTAssertEqual(mac.app("com.apple.Chess", system: true), .allowed)
        mac.pass(60 * 60)
        XCTAssertNil(mac.open)
        refuses(mac.gate.open("chess"))
        XCTAssertEqual(mac.app("com.apple.Chess", system: true), .closed(.chess), "also though it is part of macOS")
        for door in ["something_else", "urgent"] {
            opens(mac.gate.open(door, text: "opening hours of the shop"))
            mac.pass(10)
            XCTAssertEqual(mac.open, door)
            XCTAssertEqual(mac.site("chess.com"), .closed(.chess))
        }
    }

    func testResellingIsOpenOnSundaysWithoutATimer() {
        var mac = Mac("2031-01-12", "09:59")
        XCTAssertFalse(mac.doors.contains("reselling"))
        mac.pass(60)
        opens(mac.gate.open("reselling"))
        XCTAssertEqual(mac.reaches("goofish.com", "superbuy.com", "alipay.com", "ebay.de", "kleinanzeigen.de", "sheets.google.com", "claude.ai"),
                       ["goofish.com", "superbuy.com", "alipay.com", "ebay.de", "kleinanzeigen.de", "sheets.google.com"])
        mac.pass(8 * 3600 - 1)
        XCTAssertEqual(mac.open, "reselling")
        mac.pass(1)
        XCTAssertNil(mac.open)
        refuses(mac.gate.open("reselling"))
    }

    func testMaintenanceTwiceAWeek() {
        var mac = Mac("2031-01-06", "10:00")
        XCTAssertEqual(mac.app("com.apple.systempreferences"), .maintenance)
        opens(mac.gate.open("maintenance"))
        XCTAssertEqual(mac.app("com.apple.systempreferences"), .allowed)
        XCTAssertEqual(mac.app("com.google.Chrome"), .chromeWithoutDoor)
        XCTAssertEqual(mac.reaches("support.apple.com", "api.github.com", "claude.ai"), ["support.apple.com", "api.github.com"])
        mac.pass(30 * 60)
        XCTAssertNil(mac.open)
        opens(mac.gate.open("maintenance"))
        opens(mac.gate.end())
        XCTAssertNil(mac.status.maintenance)
        refuses(mac.gate.open("maintenance"))
        mac.jump(to: "2031-01-13", "03:59")
        refuses(mac.gate.open("maintenance"))
        mac.jump(to: "2031-01-13", "08:00")
        XCTAssertNotNil(mac.status.maintenance)
        opens(mac.gate.open("maintenance"))
    }

    func testGetABookIsHiddenUntilItHasASite() {
        var mac = Mac()
        XCTAssertFalse(mac.doors.contains("book"))
        refuses(mac.gate.open("book"))
        opens(mac.gate.addSite("https://www.books.example/list?page=2", to: .book, filter: none))
        XCTAssertTrue(mac.doors.contains("book"))
        for _ in 0..<2 {
            opens(mac.gate.open("book"))
            XCTAssertEqual(mac.reaches("books.example", "cdn.books.example", "example.com"), ["books.example", "cdn.books.example"])
            mac.pass(15 * 60)
            XCTAssertNil(mac.open)
        }
        refuses(mac.gate.open("book"))
    }

    // MARK: how a visit ends

    func testFifteenQuietMinutesEndAVisitWithAWarning() {
        var mac = Mac()
        opens(mac.gate.open("japanese"))
        mac.idle = 14 * 60
        mac.pass(1)
        XCTAssertEqual(mac.status.open?.idleEndsIn, 60)
        mac.idle = 15 * 60
        mac.playing = true
        mac.pass(1)
        XCTAssertEqual(mac.open, "japanese", "not while a video or call is running")
        XCTAssertNil(mac.status.open?.idleEndsIn)
        mac.playing = false
        mac.pass(1)
        XCTAssertNil(mac.open)
    }

    func testAClosedLidEndsAVisit() {
        var mac = Mac()
        opens(mac.gate.open("claude"))
        mac.pass(60)
        mac.jump(119)
        XCTAssertEqual(mac.open, "claude")
        mac.jump(120)
        XCTAssertNil(mac.open)
        XCTAssertLessThanOrEqual(mac.gate.s.file.sessions[0].used_s, 180)
    }

    func testARestartOfTheProgramKeepsTheVisitAndEveryMeter() {
        var mac = Mac()
        opens(mac.gate.open("claude"))
        mac.pass(600)
        mac.now = mac.now + 20
        mac.restart()
        XCTAssertEqual(mac.open, "claude")
        XCTAssertEqual(mac.status.open?.remaining, 35 * 60)
    }

    func testTheNight() {
        var mac = Mac("2031-01-06", "22:50")
        opens(mac.gate.open("claude"))
        XCTAssertEqual(mac.status.open?.remaining, 600)
        mac.idle = 200   // the meter stands still, the night comes anyway
        mac.pass(600)
        XCTAssertNil(mac.open)
        mac.idle = 0
        XCTAssertEqual(mac.doors, ["mail"])
        XCTAssertNil(mac.status.elseWait)
        XCTAssertNil(mac.status.maintenance)
        for door in ["claude", "japanese", "chess", "maintenance"] { refuses(mac.gate.open(door)) }
        refuses(mac.gate.open("something_else", text: "opening hours of the shop"))
        opens(mac.gate.open("mail"))
        opens(mac.gate.open("urgent"))
        opens(mac.gate.open("exception", text: "one video about the repair", place: "youtube.com"))
        mac.jump(to: "2031-01-07", "05:59")
        refuses(mac.gate.open("claude"))
        mac.pass(60)
        opens(mac.gate.open("claude"))
    }

    // MARK: Something else, I need this now, Exception

    func testSomethingElse() {
        var mac = Mac()
        refuses(mac.gate.open("something_else", text: "two words"))
        opens(mac.gate.open("something_else", text: "opening hours museum"))
        XCTAssertEqual(mac.status.waiting?.readyIn, 10)
        XCTAssertNil(mac.open)
        mac.pass(10)
        XCTAssertEqual(mac.open, "something_else")
        XCTAssertEqual(mac.status.open?.remaining, 20 * 60 - 1)
        XCTAssertEqual(mac.reaches("example.com", "docs.google.com", "goofish.com", "jpdb.io", "accounts.google.com", "npmjs.com", "stackoverflow.com"),
                       ["example.com", "docs.google.com", "goofish.com", "jpdb.io", "accounts.google.com", "npmjs.com", "stackoverflow.com"])
        XCTAssertEqual(mac.site("reddit.com"), .closed(.aimless))
        XCTAssertEqual(mac.site("netflix.com"), .closed(.streaming))
        XCTAssertEqual(mac.site("claude.ai"), .closed(.claude))
        XCTAssertEqual(mac.site("github.com"), .closed(.claude))
        XCTAssertEqual(mac.site("ebay.de"), .closed(.marketplace))
        XCTAssertEqual(mac.site("www.chess.com"), .closed(.chess))
        XCTAssertEqual(mac.site("archive.ph"), .closed(.bypass))
        mac.pass(20 * 60)
        XCTAssertEqual(mac.status.question, .init(kind: "answer", purpose: "opening hours museum"))
        mac.gate.answer("drifted")
        XCTAssertNil(mac.status.question)
        XCTAssertEqual(mac.gate.s.file.sessions[0].answer, .drifted)
    }

    func testTheWaitGrowsAndLongOnesNeedATap() {
        var mac = Mac()
        var waits: [Int] = []
        for _ in 0..<9 {
            opens(mac.gate.open("something_else", text: "opening hours museum"))
            let w = mac.status.waiting!.readyIn
            waits.append(w)
            mac.pass(w)
            if w > 60 {
                XCTAssertNil(mac.open)
                XCTAssertEqual(mac.status.waiting?.needsTap, true)
                opens(mac.gate.confirm())
            }
            XCTAssertEqual(mac.open, "something_else")
            opens(mac.gate.end())
        }
        XCTAssertEqual(waits, [10, 10, 10, 60, 60, 180, 180, 600, 600])
        opens(mac.gate.open("something_else", text: "opening hours museum"))
        mac.pass(600 + 301)
        XCTAssertNil(mac.status.waiting, "nobody came back for it")
        opens(mac.gate.open("something_else", text: "opening hours museum"))
        mac.gate.cancelWaiting()
        mac.pass(700)
        XCTAssertNil(mac.open)
        XCTAssertEqual(mac.gate.s.file.sessions.count, 9, "a cancelled wait doesn't count")
    }

    func testSomethingElseGoesOnAfterTheNextWait() {
        var mac = Mac()
        opens(mac.gate.open("something_else", text: "opening hours museum"))
        mac.pass(10 + 18 * 60 + 5)
        XCTAssertEqual(mac.status.open?.renewWait, 10)
        opens(mac.gate.renew())
        XCTAssertEqual(mac.status.open?.renewsIn, 10)
        let id = mac.status.open?.id
        mac.pass(10)
        XCTAssertNotEqual(mac.status.open?.id, id)
        XCTAssertGreaterThan(mac.status.open!.remaining, 19 * 60)
    }

    func testINeedThisNow() {
        for (date, time) in [("2031-01-06", "10:00"), ("2031-01-07", "02:00"), ("2031-01-07", "23:30"), ("2031-01-07", "03:59")] {
            var mac = Mac(date, time)
            opens(mac.gate.open("urgent"))
            XCTAssertEqual(mac.open, "urgent", "at once, at \(time)")
            XCTAssertEqual(mac.status.open?.remaining, 20 * 60)
            XCTAssertEqual(mac.reaches("example.com", "claude.ai", "ebay.de", "mail.google.com", "goofish.com", "jpdb.io").count, 6)
            for s in ["reddit.com", "youtube.com", "netflix.com", "chess.com", "archive.ph", "discord.com"] { XCTAssertNotEqual(mac.site(s), .allowed, s) }
            XCTAssertEqual(mac.app("com.example.anything"), .whileOpen)
            XCTAssertEqual(mac.app("com.apple.systempreferences"), .allowed)
            for a in ["com.apple.Safari", "com.hnc.Discord", "com.valvesoftware.steam", "com.apple.Chess", "com.apple.TV"] {
                XCTAssertNotEqual(mac.app(a, system: true), .allowed, a)
            }
        }
        var mac = Mac()
        var waits: [Int] = []
        for i in 0..<6 {
            waits.append(mac.status.urgentWait)
            opens(mac.gate.open("urgent"))
            mac.pass(30)
            XCTAssertEqual(mac.open, "urgent")
            opens(mac.gate.end())
            XCTAssertEqual(mac.status.question?.kind, "what")
            mac.gate.answer(i == 0 ? nil : "the train")
        }
        XCTAssertEqual(waits, [0, 0, 0, 30, 30, 30])
    }

    func testAnExceptionOpensOneAimlessSiteAndNothingElse() {
        var mac = Mac()
        refuses(mac.gate.open("exception", text: "too short", place: "youtube.com"))
        refuses(mac.gate.open("exception", text: "a long enough reason", place: "example.com"))
        refuses(mac.gate.open("exception", text: "a long enough reason"))
        opens(mac.gate.open("exception", text: "a long enough reason", place: "youtube.com"))
        XCTAssertEqual(mac.status.waiting?.readyIn, 60)
        mac.pass(60)
        XCTAssertEqual(mac.open, "exception")
        XCTAssertEqual(mac.reaches("www.youtube.com", "i.ytimg.com", "r1.googlevideo.com", "reddit.com", "example.com"),
                       ["www.youtube.com", "i.ytimg.com", "r1.googlevideo.com"])
        XCTAssertEqual(mac.app("com.hnc.Discord"), .closed(.aimless))
        mac.pass(5 * 60)
        XCTAssertNil(mac.open)
        opens(mac.gate.open("exception", text: "a long enough reason", place: "discord.com"))
        XCTAssertEqual(mac.status.waiting?.readyIn, 180)
        mac.pass(180)
        opens(mac.gate.confirm())
        XCTAssertEqual(mac.app("com.hnc.Discord"), .allowed)
        mac.jump(to: "2031-01-07", "20:00")
        XCTAssertEqual(mac.status.exceptionWait, 300, "never under 5 minutes after 20:00")
    }

    // MARK: programs

    func testPrograms() {
        var mac = Mac()
        XCTAssertEqual(mac.app("com.apple.Preview", system: true), .allowed)
        XCTAssertEqual(mac.app("net.ankiweb.dtop"), .allowed)
        XCTAssertEqual(mac.app("com.example.windowmanager", window: false), .allowed, "small programs without a Dock icon are left alone")
        XCTAssertEqual(mac.app("com.nordvpn.macos", window: false), .closed(.bypass), "unless they are on a list")
        XCTAssertEqual(mac.app("com.anthropic.claudefordesktop"), .allowed, "it may stay open, without internet")
        XCTAssertEqual(mac.app("com.google.Chrome"), .chromeWithoutDoor)
        XCTAssertEqual(mac.app("com.example.editor"), .unknown)
        opens(mac.gate.openToday("com.example.editor", name: "Editor"))
        XCTAssertEqual(mac.app("com.example.editor"), .allowed)
        for app in ["com.google.Chrome", "com.apple.Safari", "com.valvesoftware.steam", "com.apple.systempreferences"] { refuses(mac.gate.openToday(app, name: app)) }
        mac.jump(to: "2031-01-07", "03:59")
        XCTAssertEqual(mac.app("com.example.editor"), .allowed)
        mac.pass(60)
        XCTAssertEqual(mac.app("com.example.editor"), .unknown)
        opens(mac.gate.addApp("com.example.editor", name: "Editor"))
        XCTAssertEqual(mac.app("com.example.editor"), .allowed)
        for app in ["com.google.Chrome", "com.apple.Safari", "com.hnc.Discord", "com.apple.systempreferences", "bad id", ""] { refuses(mac.gate.addApp(app, name: app)) }
    }

    // MARK: My page

    func testWhatCanNeverBeAddedWithAndWithoutLockDown() {
        for locked in [false, true] {
            var mac = Mac()
            if locked { opens(mac.gate.lockDown(user: "someone")) }
            for t in OwnPage.Target.allCases where t != .closed {
                for s in ["reddit.com", "old.reddit.com", "https://m.youtube.com/watch?v=x", "netflix.com", "archive.ph", "steampowered.com", "adult.example"] {
                    refuses(mac.gate.addSite(s, to: t, filter: { $0 == "adult.example" }))
                }
                if t != .chess { refuses(mac.gate.addSite("chess.com", to: t, filter: none)) }
                if t != .claude { refuses(mac.gate.addSite("api.github.com", to: t, filter: none)) }
                if t != .reselling { refuses(mac.gate.addSite("ebay.de", to: t, filter: none)) }
            }
            XCTAssertEqual(mac.gate.s.own, OwnPage())
        }
        // Even if such an entry gets in some other way, it does nothing.
        var state = GateState(now: Mac().now)
        state.own.sites = [.everywhere: ["reddit.com", "chess.com"], .mail: ["youtube.com"]]
        var mac = Mac()
        mac.gate = Gate(state, now: mac.now, tz: berlin)
        XCTAssertEqual(mac.reaches("reddit.com", "chess.com"), [])
        opens(mac.gate.open("mail"))
        XCTAssertEqual(mac.reaches("youtube.com", "reddit.com"), [])
    }

    func testSitesOnMyPage() {
        var mac = Mac()
        opens(mac.gate.addSite("shop.example", to: .everywhere, filter: none))
        XCTAssertEqual(mac.reaches("shop.example", "cdn.shop.example"), ["shop.example", "cdn.shop.example"], "also on the locked screen")
        refuses(mac.gate.addSite("shop.example", to: .everywhere, filter: none))
        opens(mac.gate.addSite("forum.example", to: .closed, filter: none))
        refuses(mac.gate.addSite("forum.example", to: .mail, filter: none))
        opens(mac.gate.open("urgent"))
        XCTAssertEqual(mac.site("forum.example"), .closed(.aimless))
        opens(mac.gate.open("exception", text: "a long enough reason", place: "forum.example"))
        mac.pass(60)
        XCTAssertEqual(mac.reaches("www.forum.example", "reddit.com"), ["www.forum.example"])
        opens(mac.gate.addSite("mychess.example", to: .chess, filter: none))
        opens(mac.gate.open("chess"))
        XCTAssertEqual(mac.reaches("mychess.example", "chess.com"), ["mychess.example", "chess.com"])
        for s in ["google.com", "docs.google.com"] { refuses(mac.gate.addSite(s, to: .closed, filter: none)) }
        opens(mac.gate.removeSite("forum.example", from: .closed))
        opens(mac.gate.open("urgent"))
        XCTAssertEqual(mac.site("forum.example"), .allowed)
    }

    func testReadingWhatWasPasted() {
        let good = ["https://www.example.com/a?b=c": "example.com", " Example.COM ": "example.com", "http://user@sub.example.co.uk:8080/": "sub.example.co.uk",
                    "someone.github.io": "someone.github.io", "xn--bcher-kva.example": "xn--bcher-kva.example"]
        for (text, site) in good { XCTAssertEqual(OwnPage.site(from: text), site) }
        for text in ["", "com", "co.uk", "github.io", "1.2.3.4", "http://[::1]/", "a b.com", "*.com", "-a.com", "example", "=x.com", "googleusercontent.com", "münchen.de"] {
            XCTAssertNil(OwnPage.site(from: text), text)
        }
        let id = "abcdefghijklmnopabcdefghijklmnop"
        XCTAssertEqual(OwnPage.chromeExtension(from: "https://chromewebstore.google.com/detail/some-name/\(id)?hl=en"), .init(id: id, name: "Some name"))
        XCTAssertEqual(OwnPage.chromeExtension(from: "https://chromewebstore.google.com/detail/\(id)"), .init(id: id, name: id))
        XCTAssertEqual(OwnPage.chromeExtension(from: id), .init(id: id, name: id))
        XCTAssertNil(OwnPage.chromeExtension(from: "https://chromewebstore.google.com/detail/some-name"))
    }

    func testTheDocumentAndExtensions() {
        var mac = Mac()
        for s in ["http://docs.google.com/x", "https://example.com/x", "nonsense", "javascript:alert(1)"] { refuses(mac.gate.setDocument(s)) }
        opens(mac.gate.setDocument("https://docs.google.com/document/d/example/edit"))
        XCTAssertTrue(mac.status.hasDocument)
        opens(mac.gate.open("mail", document: true))
        XCTAssertEqual(mac.status.open?.launch, [Launch("com.google.Chrome", ["https://docs.google.com/document/d/example/edit"])])
        let id = "abcdefghijklmnopabcdefghijklmnop"
        XCTAssertEqual(mac.gate.access.chromeSettings["ExtensionInstallAllowlist"] as? [String], [])
        XCTAssertEqual(mac.gate.access.chromeSettings["ExtensionInstallBlocklist"] as? [String], ["*"])
        opens(mac.gate.addExtension("https://chromewebstore.google.com/detail/name/\(id)"))
        XCTAssertEqual(mac.gate.access.chromeSettings["ExtensionInstallAllowlist"] as? [String], [id])
        opens(mac.gate.removeExtension(id))
        XCTAssertEqual(mac.gate.access.chromeSettings["ExtensionInstallAllowlist"] as? [String], [])
    }

    // MARK: looser waits, stricter doesn't

    func testWithLockDownLooserWaitsADayAndStricterIsInstant() {
        var mac = Mac()
        opens(mac.gate.addSite("old.example", to: .closed, filter: none))
        opens(mac.gate.lockDown(user: "someone"))
        opens(mac.gate.addSite("new.example", to: .everywhere, filter: none))
        opens(mac.gate.addApp("com.example.editor", name: "Editor"))
        opens(mac.gate.removeSite("old.example", from: .closed))
        opens(mac.gate.addSite("bad.example", to: .closed, filter: none))
        XCTAssertEqual(mac.site("new.example"), .unknown)
        XCTAssertEqual(mac.app("com.example.editor"), .unknown)
        XCTAssertEqual(mac.site("old.example"), .closed(.aimless))
        XCTAssertEqual(mac.site("bad.example"), .closed(.aimless))
        var p = mac.gate.page()
        XCTAssertEqual(p.groups.first { $0.id == "everywhere" }?.sites.first?.opensIn, 24 * 3600)
        XCTAssertEqual(p.groups.first { $0.id == "closed" }?.sites.map(\.name), ["bad.example", "old.example"])
        XCTAssertEqual(p.groups.first { $0.id == "closed" }?.sites.map(\.opensIn), [nil, 24 * 3600])
        XCTAssertEqual(p.updateRules, 0)
        mac.jump(24 * 3600 - 1)
        XCTAssertEqual(mac.site("new.example"), .unknown)
        mac.jump(1)
        XCTAssertEqual(mac.site("new.example"), .allowed)
        XCTAssertEqual(mac.app("com.example.editor"), .allowed)
        XCTAssertEqual(mac.site("old.example"), .unknown)
        p = mac.gate.page()
        XCTAssertEqual(p.groups.first { $0.id == "closed" }?.sites.map(\.name), ["bad.example"])
        opens(mac.gate.removeSite("new.example", from: .everywhere))
        XCTAssertEqual(mac.site("new.example"), .unknown, "stricter is instant")
    }

    func testLooserRulesOfAnUpdateWaitOnlyWithLockDown() {
        for locked in [false, true] {
            var mac = Mac()
            if locked { opens(mac.gate.lockDown(user: "someone")) }
            // The version before had 30 minutes of Claude, no zoom.us, and one more closed site.
            var old = mac.gate.s
            old.active![.claude_visit_min] = .number(30)
            old.active![.mail_visit_min] = .number(45)
            old.active![.door_places] = .texts(old.active!.list(.door_places).filter { $0 != "japanese:zoom.us" })
            old.active![.closed] = .texts(old.active!.list(.closed) + ["aimless:was-closed.example"])
            mac.gate = Gate(old, now: mac.now, tz: berlin)
            opens(mac.gate.open("mail"))
            XCTAssertEqual(mac.status.open?.remaining, 30 * 60, "stricter at once")
            opens(mac.gate.open("claude"))
            XCTAssertEqual(mac.status.open?.remaining, (locked ? 30 : 45) * 60)
            opens(mac.gate.open("japanese"))
            XCTAssertEqual(mac.site("zoom.us"), locked ? .unknown : .allowed)
            XCTAssertEqual(mac.site("was-closed.example"), locked ? .closed(.aimless) : .unknown)
            XCTAssertEqual(mac.gate.page().updateRules, locked ? 2 : 0)
            mac.jump(24 * 3600)
            opens(mac.gate.open("claude"))
            XCTAssertEqual(mac.status.open?.remaining, 45 * 60)
        }
    }

    // MARK: ways out

    func testEmergencyOffEndsAtFour() {
        for (date, time, back) in [("2031-01-06", "10:00", "2031-01-07"), ("2031-01-07", "01:00", "2031-01-07"), ("2031-01-07", "04:00", "2031-01-08")] {
            var mac = Mac(date, time)
            opens(mac.gate.lockDown(user: "someone"))
            opens(mac.gate.open("mail"))
            mac.gate.turnOff()
            XCTAssertEqual(mac.gate.access.mode, .off)
            XCTAssertEqual(mac.status.state, "off")
            XCTAssertEqual(mac.reaches("reddit.com", "example.com"), ["reddit.com", "example.com"])
            XCTAssertEqual(mac.app("com.apple.Safari"), .allowed)
            refuses(mac.gate.open("mail"))
            mac.now = mac.now + 60
            mac.restart()
            XCTAssertEqual(mac.gate.access.mode, .off, "also after a restart")
            mac.jump(localTime(date: back, time: "04:00", tz: berlin) - mac.now - 1)
            XCTAssertEqual(mac.gate.access.mode, .off)
            mac.jump(1)
            XCTAssertEqual(mac.gate.access.mode, .locked)
            XCTAssertNotNil(mac.gate.s.lockdown, "lock-down stays as it was")
        }
        var mac = Mac()
        mac.gate.turnOff()
        mac.gate.turnOn()
        XCTAssertEqual(mac.gate.access.mode, .locked)
        XCTAssertEqual(mac.gate.events.filter { ["off", "on"].contains($0.kind) }.map(\.kind), ["off", "on"])
    }

    func testUninstallAndLockDown() {
        var mac = Mac()
        opens(mac.gate.uninstall())
        XCTAssertTrue(mac.gate.uninstallIsDue, "at once without lock-down")
        mac = Mac()
        opens(mac.gate.lockDown(user: "someone"))
        opens(mac.gate.uninstall())
        XCTAssertFalse(mac.gate.uninstallIsDue)
        mac.jump(24 * 3600 - 1)
        XCTAssertFalse(mac.gate.uninstallIsDue)
        mac.jump(1)
        XCTAssertTrue(mac.gate.uninstallIsDue)
        mac.gate.cancelUninstall()
        XCTAssertFalse(mac.gate.uninstallIsDue)
        for _ in 0..<2 {   // more than once
            opens(mac.gate.endLockDown())
            mac.jump(3600)
            mac.gate.keepLockDown()
            mac.jump(24 * 3600)
            XCTAssertTrue(mac.status.lockdown)
            opens(mac.gate.endLockDown())
            mac.jump(24 * 3600)
            XCTAssertFalse(mac.status.lockdown)
            opens(mac.gate.lockDown(user: "someone"))
        }
    }

    // MARK: the day

    func testTheDayTurnsAtFourInBerlinAndTokyoAndAcrossBothClockChanges() {
        for id in ["Europe/Berlin", "Asia/Tokyo"] {
            for date in ["2031-01-07", "2031-03-30", "2031-10-26"] {   // the last two: the clocks change in Berlin
                let before = addDays(date, -1), label = "\(id) \(date)"
                var mac = Mac(before, "12:00", tz: TimeZone(identifier: id)!)
                opens(mac.gate.open("chess"))
                mac.jump(60); mac.pass(60)
                opens(mac.gate.end())
                // The real date, the time, and the day it counts to.
                for (real, time, day) in [(before, "23:59", before), (date, "00:30", before), (date, "03:59", before), (date, "04:00", date), (date, "23:59", date)] {
                    mac.jump(to: real, time)
                    XCTAssertEqual(mac.gate.s.day?.date, day, "\(label) \(time)")
                    let used = usedSeconds(known: [.mac: mac.gate.s.file], today: day, kind: .chess)
                    XCTAssertEqual(used, day == before ? 120 : 0, "\(label) \(time)")
                }
                mac.jump(to: addDays(date, 1), "10:00")
                mac.gate.turnOff()
                XCTAssertEqual(mac.gate.s.off_until, localTime(date: addDays(date, 2), time: "04:00", tz: mac.tz))
            }
        }
    }

    func testChangingTheTimeZoneGivesNoNewDay() {
        var mac = Mac("2031-01-06", "19:00")
        opens(mac.gate.open("chess"))
        mac.pass(60 * 60)
        mac.tz = TimeZone(identifier: "Asia/Tokyo")!   // 04:00 there
        mac.jump(60)
        XCTAssertEqual(mac.gate.s.day?.date, "2031-01-06")
        refuses(mac.gate.open("chess"))
    }

    // MARK: notes, refused names, history

    func testNotes() {
        var mac = Mac()
        refuses(mac.gate.addNote("  "))
        opens(mac.gate.addNote("look up the museum"))
        XCTAssertEqual(mac.status.notes.map(\.text), ["look up the museum"])
        mac.gate.tickNote(mac.status.notes[0].id)
        XCTAssertEqual(mac.status.notes, [])
    }

    func testRefusedNames() {
        var mac = Mac()
        mac.gate.wasRefused("cdn.shop.example")
        XCTAssertEqual(mac.gate.page().refused, [], "only while a door is open")
        opens(mac.gate.open("mail"))
        for n in ["cdn.shop.example", "img.shop.example", "www.google-analytics.com", "maps.google.com", "a.b.example.co.uk", "localhost"] { mac.gate.wasRefused(n) }
        XCTAssertEqual(Set(mac.gate.page().refused), ["shop.example", "maps.google.com", "example.co.uk"])
        XCTAssertEqual(mac.gate.page().refusedDoor, "mail")
        opens(mac.gate.addSite("shop.example", to: .mail, filter: none))
        XCTAssertFalse(mac.gate.page().refused.contains("shop.example"))
        opens(mac.gate.end())
        XCTAssertEqual(mac.gate.page().refused.count, 2, "still there right after the visit")
        mac.pass(600)
        XCTAssertEqual(mac.gate.page().refused, [])
        opens(mac.gate.open("maintenance"))
        mac.gate.wasRefused("shop2.example")
        XCTAssertEqual(mac.gate.page().refused, [])
    }

    func testTheCategoryFilterAndWaysAround() {
        var mac = Mac()
        opens(mac.gate.addSite("shop.example", to: .everywhere, filter: none))
        for door in [nil, "mail", "urgent"] {
            if let door { opens(mac.gate.open(door)) }
            XCTAssertEqual(mac.gate.access.site("shop.example", filter: { _ in true }), .filtered)
            XCTAssertEqual(mac.site("mask.icloud.com"), .closed(.bypass))
            XCTAssertEqual(mac.site("dns.google"), .closed(.bypass))
            XCTAssertEqual(mac.reaches("gateway.icloud.com", "time.apple.com", "ocsp.apple.com", "sync.ankiweb.net").count, 4)
        }
    }

    func testThisWeek() throws {
        var mac = Mac("2031-01-06", "10:00")
        opens(mac.gate.open("mail")); mac.pass(600); opens(mac.gate.end())
        opens(mac.gate.open("something_else", text: "opening hours museum")); mac.pass(10 + 300); opens(mac.gate.end())
        mac.gate.answer("found")
        opens(mac.gate.open("urgent")); mac.pass(120); opens(mac.gate.end())
        mac.gate.answer("the train was cancelled")
        mac.jump(to: "2031-01-08", "10:00")
        mac.gate.turnOff()
        let text = try mac.gate.events.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }.joined(separator: "\n") + "\nnot readable\n"
        let w = Week(history: text, today: "2031-01-08", tz: berlin)
        XCTAssertEqual(w.days.map(\.minutes), [17, nil, 0, nil, nil, nil, nil], "a day without data isn't zero")
        XCTAssertEqual(w.minutes, 17)
        XCTAssertEqual(w.doors.first, .init(id: "Mail, Docs and Sheets", name: "Mail, Docs and Sheets", visits: 1, minutes: 10))
        XCTAssertEqual([w.found, w.notYet, w.drifted, w.unanswered, w.waited_s], [1, 0, 0, 0, 10])
        XCTAssertEqual(w.urgent.map(\.text), ["the train was cancelled"])
        XCTAssertEqual(w.changes.map(\.text), ["Emergency off"])
        XCTAssertEqual(w.visits.count, 3)
        XCTAssertEqual(Week(history: text, today: "2031-01-13", tz: berlin).visits, [], "a new week")
    }

    func testDamagedPartsDontTakeTheRestWithThem() throws {
        var mac = Mac()
        opens(mac.gate.lockDown(user: "someone"))
        opens(mac.gate.addNote("keep me"))
        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(mac.gate.s)) as! [String: Any]
        raw["visit"] = "nonsense"; raw["own"] = 3; raw["from_a_newer_version"] = true
        let s = try JSONDecoder().decode(GateState.self, from: JSONSerialization.data(withJSONObject: raw))
        XCTAssertEqual(s.lockdown?.user, "someone")
        XCTAssertEqual(s.file.notes.count, 1)
        XCTAssertNil(s.visit)
    }
}
