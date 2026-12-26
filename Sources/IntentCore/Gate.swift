import Foundation

/// Everything the guard remembers. One file that only the daemon can read and write.
public struct GateState: Codable, Equatable {
    /// This Mac's own file in the shared format. From Phase 5 on it is the one that syncs.
    public var file: DeviceFile
    public var day: Day?
    public var active: Rules?
    public var pending: [Pending] = []
    public var own = OwnPage()
    public var visit: Visit?
    public var waiting: Waiting?
    public var question: Question?
    /// When Maintenance was used.
    public var maintenance: [Moment] = []
    public var lockdown: Lockdown?
    public var off_until: Moment?
    public var uninstall_at: Moment?
    public var anchor: Anchor?

    /// The visit that is open. Seconds and state are in the session with the same id.
    public struct Visit: Codable, Equatable {
        public var id: String
        /// Nil: Maintenance, which only the Mac knows.
        public var door: Door?
        public var purpose: String?
        public var place: String?
        public var document: Bool
        public var started: Moment
        public var renewed: Bool
        /// Only Maintenance.
        public var ends: Moment?
        var name: String { door.map(Gate.name) ?? "Maintenance" }
    }
    public struct Waiting: Codable, Equatable {
        public var door: Door, text: String?, place: String?, ready: Moment, wait: Int
        /// Goes on with the visit that is open now.
        public var renewal: Bool
    }
    public struct Question: Codable, Equatable { public var id: String, kind: String, purpose: String? }
    public struct Lockdown: Codable, Equatable { public var user: String, since: Moment, ends: Moment? }

    public init(now: Moment) { file = DeviceFile(device: .mac, written_at: now, guard_version: BuildInfo.version) }

    /// One unreadable part doesn't take the rest with it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func part<T: Decodable>(_ k: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil }
        file = try c.decode(DeviceFile.self, forKey: .file)
        day = part(.day); active = part(.active); pending = part(.pending) ?? []; own = part(.own) ?? OwnPage()
        visit = part(.visit); waiting = part(.waiting); question = part(.question); maintenance = part(.maintenance) ?? []
        lockdown = part(.lockdown); off_until = part(.off_until); uninstall_at = part(.uninstall_at); anchor = part(.anchor)
    }
}

/// One line of the Mac's own history, for "This week". Never an address or a title.
public struct Event: Codable, Equatable {
    public var at: Moment
    /// day, open, end, answer, off, on, lockdown, unlock, uninstall, page, app, update
    public var kind: String
    public var id: String?
    public var door: String?
    public var text: String?
    public var seconds: Int?
    public var wait: Int?
}

/// The Mac's guard without the Mac: every decision, no effect. The daemon calls it once a second and for every tap,
/// and carries out what `access` says.
public struct Gate {
    public private(set) var s: GateState
    public private(set) var now: Moment
    public private(set) var tz: TimeZone
    private var idle = 0
    private var playing = false
    private var lastTick: Moment?
    /// New history lines. The daemon writes them down and empties this.
    public var events: [Event] = []
    public private(set) var refused = Refused()
    private var lastDoor: Door?
    /// Nothing waits and nothing changed, so the rules needn't be compared again every second.
    private var rulesSettled = false

    public static let idleEnd = 15 * 60, inUse = 2 * 60, warning = 2 * 60, maintenanceMin = 30, maintenancePerWeek = 2
    /// Longer waits need a tap at the end, for which there are 5 minutes.
    static let opensByItself = 60, tapWithin = 300
    static let fixedDoors: [Door] = [.claude, .mail, .japanese, .book, .reselling, .chess]

    public init(_ state: GateState?, now: Moment, tz: TimeZone) {
        s = state ?? GateState(now: now)
        self.now = now; self.tz = tz
        s.file.guard_version = BuildInfo.version
        update()
    }

    static func name(_ door: Door) -> String {
        switch door {
        case .claude: return "Claude and coding"
        case .mail: return "Mail, Docs and Sheets"
        case .japanese: return "Japanese"
        case .book: return "Get a book"
        case .reselling: return "Reselling"
        case .chess: return "Chess"
        case .something_else: return "Something else"
        case .urgent: return "I need this now"
        case .exception: return "Exception"
        case .mistake: return "Opened for today"
        default: return door.rawValue
        }
    }

    // MARK: what is open

    var rules: Rules { s.active ?? .defaults }
    public var today: String { s.day?.date ?? dayOf(now: now, tz: tz) }
    private var known: Known { [.mac: s.file] }
    public var isOff: Bool { s.off_until != nil }

    public var access: Access {
        var mode = Access.Mode.locked
        if isOff { mode = .off } else if let v = s.visit { mode = v.door.map { .open($0, place: v.place) } ?? .maintenance }
        let mistakes = s.file.sessions.filter { $0.kind == .mistake && $0.day == today }.compactMap(\.place)
        return Access(mode: mode, rules: rules, today: Set(mistakes))
    }

    private func ask(_ door: Door, text: String? = nil, place: String? = nil) -> Answer {
        let category: SiteCategory
        switch door {
        case .claude: category = .claude
        case .mail: category = .mail
        case .japanese: category = .japanese
        case .book: category = .book
        case .chess: category = .chess
        case .reselling: category = .marketplace
        case .exception: category = place.map { sortSite(site: $0, rules: rules) } ?? .aimless
        default: category = .web
        }
        // Without sync the Mac counts alone, see "Before sync is set up" in contract/README.md.
        return mayOpen(Ask(now: now, today: today, tz: tz, device: .mac, online: false, known: known, rules: rules,
                           door: door, category: category, text: text, place: place))
    }

    static func explain(_ why: Why, _ rules: Rules) -> String {
        switch why {
        case .closed_at_night: return "Closed for the night. It opens again at \(rules.time(.computers_open))."
        case .outside_window: return "Reselling opens on Sundays, \(rules.time(.reselling_from)) to \(rules.time(.reselling_to))."
        case .used_up: return "Today's minutes are used up."
        case .limit_reached: return "That was the last one for today."
        case .text_too_short: return "Write a few more words."
        case .history_lost, .history_not_loaded: return "The history isn't loaded, so meters stay closed until 04:00."
        case .not_behind_this_door: return "This door can't open that."
        default: return "That can't open now."
        }
    }

    // MARK: time passes

    /// Called every second. `idle` is the time since the last key or mouse, `playing` means a video or call is running.
    public mutating func tick(now: Moment, tz: TimeZone, idle: Int, playing: Bool) {
        let passed = lastTick.map { max(0, now - $0) } ?? 0
        self.now = now; self.tz = tz; self.idle = idle; self.playing = playing
        lastTick = now
        update()
        if let end = s.off_until, now >= end { turnOn(why: "by itself") }
        if isOff { return }
        // First the wait: a renewed visit that is ready begins before the old one ends, so nothing is cut.
        if let w = s.waiting, now >= w.ready {
            if w.wait <= Self.opensByItself || (w.renewal && s.visit != nil) { begin(w) }
            else if now - w.ready > Self.tapWithin { s.waiting = nil }
        }
        if s.visit != nil { visitTick(passed) }
    }

    /// The day, the rules, and everything that was set for later.
    private mutating func update() {
        let d = currentDay(own: s.day, phone: nil, tz: tz, now: now)
        if d != s.day {
            if d.date != s.day?.date { log("day", text: d.date) }
            s.day = d
            s.file.sessions = prune(sessions: s.file.sessions, today: d.date)
            s.maintenance = s.maintenance.filter { now - $0 < 14 * 86400 }
        }
        if let end = s.lockdown?.ends, now >= end {
            s.lockdown = nil
            log("unlock")
        }
        if rulesSettled { return }
        let wanted = SiteLists.wanted(s.own)
        // The very first start has nothing to compare with: these are simply the rules.
        let next = applyRules(active: s.active ?? wanted, pending: s.pending, wanted: wanted, waits: s.lockdown != nil, now: now)
        s.active = next.active
        s.pending = next.pending
        rulesSettled = next.pending.isEmpty
    }

    private func session(_ v: GateState.Visit) -> Session? { s.file.sessions.last { $0.id == v.id } }

    /// Seconds left of the open visit.
    private var remaining: Int {
        guard let v = s.visit else { return 0 }
        if let end = v.ends { return max(0, end - now) }
        guard let door = v.door, let x = session(v) else { return 0 }
        let left = x.granted_s - x.used_s
        // A meter can stand still, but the night comes anyway.
        guard meter(of: door) != nil else { return left }
        return min(left, max(0, guardSeconds(rules.time(.computers_close)) - local(now, tz).seconds))
    }

    private mutating func visitTick(_ passed: Int) {
        guard let v = s.visit else { return }
        if let door = v.door {
            guard let i = s.file.sessions.lastIndex(where: { $0.id == v.id }) else { s.visit = nil; return }
            var seconds = passed
            // Claude and chess count only while the Mac is in use. A closed lid is never use.
            if meter(of: door) != nil {
                let used = counts(visible: true, in_use: idle < Self.inUse, playing: playing) && passed < ExchangeTimes.ownGapS
                seconds = used ? passed : 0
            }
            s.file.sessions[i] = beat(session: s.file.sessions[i], seconds: seconds, now: now)
            if s.file.sessions[i].state != .open { finish("time"); return }
            if closedAtNight(door: door, now: now, tz: tz, rules: rules) { finish("night"); return }
        } else if remaining == 0 { finish("time"); return }
        if idle >= Self.idleEnd && !playing { finish("idle") }
    }

    private mutating func finish(_ why: String) {
        guard let v = s.visit else { return }
        var used = v.ends == nil ? 0 : now - v.started
        if let i = s.file.sessions.lastIndex(where: { $0.id == v.id }) {
            s.file.sessions[i].state = .ended
            s.file.sessions[i].beat_at = now
            used = s.file.sessions[i].used_s
        }
        log("end", id: v.id, door: v.door?.rawValue ?? "maintenance", text: why, seconds: used)
        s.visit = nil
        if v.door == .something_else { s.question = .init(id: v.id, kind: "answer", purpose: v.purpose) }
        if v.door == .urgent { s.question = .init(id: v.id, kind: "what", purpose: nil) }
    }

    private mutating func log(_ kind: String, id: String? = nil, door: String? = nil, text: String? = nil, seconds: Int? = nil, wait: Int? = nil) {
        events.append(Event(at: now, kind: kind, id: id, door: door, text: text, seconds: seconds, wait: wait))
    }

    // MARK: opening and closing

    /// A tap on a door. `text` is the purpose or reason, `place` the one site of an Exception.
    public mutating func open(_ name: String, text: String? = nil, place: String? = nil, document: Bool = false) -> IPCResponse {
        if isOff { return .fail("Intent Mode is off.") }
        if name == "maintenance" { return openMaintenance() }
        guard let door = Door(rawValue: name), Self.fixedDoors.contains(door) || [.something_else, .urgent, .exception].contains(door) else {
            return .fail("There is no such door.")
        }
        if door == .book && bookIsEmpty { return .fail("Add a book site on My page first.") }
        if door == .exception && !SiteLists.exceptionPlaces(s.own).contains(where: { $0.id == place }) { return .fail("Choose a site.") }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch ask(door, text: trimmed, place: place) {
        case .no(let why): return .fail(Self.explain(why, rules))
        case .yes(let seconds, let wait):
            if let seconds, seconds < 60 { return .fail("That closes in less than a minute.") }
            let w = GateState.Waiting(door: door, text: trimmed.map { String($0.prefix(300)) }, place: door == .exception ? place : nil,
                                      ready: now + wait, wait: wait, renewal: false)
            if wait > 0 { s.waiting = w } else { begin(w, document: document) }
            return .done()
        }
    }

    /// The tap at the end of a long wait.
    public mutating func confirm() -> IPCResponse {
        guard let w = s.waiting else { return .fail("Nothing is waiting.") }
        guard now >= w.ready else { return .fail("\(w.ready - now) more seconds.") }
        begin(w)
        return s.visit == nil ? .fail("That can't open any more.") : .done()
    }

    public mutating func cancelWaiting() { s.waiting = nil }

    private mutating func begin(_ w: GateState.Waiting, document: Bool = false) {
        s.waiting = nil
        // Asked again, because it may have got late meanwhile.
        guard case .yes(let seconds, _) = ask(w.door, text: w.text, place: w.place), let seconds else { return }
        let renewed = w.renewal && s.visit?.door == w.door
        finish(renewed ? "renewed" : "another door")
        s.question = nil
        let id = "mac-\(UUID().uuidString.lowercased())"
        s.file.sessions.append(Session(id: id, day: today, kind: w.door, state: .open, started_at: now, place: w.place,
                                       granted_s: seconds, beat_at: now))
        s.visit = .init(id: id, door: w.door, purpose: w.text, place: w.place, document: document, started: now, renewed: renewed, ends: nil)
        lastDoor = w.door
        log("open", id: id, door: w.door.rawValue, text: w.door == .exception ? [w.place, w.text].compactMap { $0 }.joined(separator: ": ") : w.text, wait: w.wait)
    }

    private var maintenanceLeft: Int {
        let week = mondayOf(today)
        return Self.maintenancePerWeek - s.maintenance.filter { mondayOf(dayOf(now: $0, tz: tz)) == week }.count
    }
    /// Maintenance follows the same night as the doors.
    private var isNight: Bool { closedAtNight(door: .claude, now: now, tz: tz, rules: rules) }

    private mutating func openMaintenance() -> IPCResponse {
        if isNight { return .fail(Self.explain(.closed_at_night, rules)) }
        guard maintenanceLeft > 0 else { return .fail("Maintenance was open twice this week. \"I need this now\" opens System Settings too.") }
        finish("another door")
        s.waiting = nil; s.question = nil
        s.maintenance.append(now)
        let untilNight = guardSeconds(rules.time(.computers_close)) - local(now, tz).seconds
        let id = "maintenance-\(UUID().uuidString.lowercased())"
        s.visit = .init(id: id, door: nil, purpose: nil, place: nil, document: false, started: now, renewed: false,
                        ends: now + min(Self.maintenanceMin * 60, untilNight))
        log("open", id: id, door: "maintenance")
        return .done()
    }

    public mutating func end() -> IPCResponse {
        guard s.visit != nil else { return .fail("Nothing is open.") }
        s.waiting = nil
        finish("done")
        return .done()
    }

    /// The wait before one more visit through the same door, or nil when that isn't possible now.
    private var renewWait: Int? {
        guard let v = s.visit, let door = v.door, remaining <= Self.warning, s.waiting == nil,
              [.claude, .mail, .japanese, .book, .something_else, .urgent].contains(door),
              case .yes(let seconds, let wait) = ask(door, text: v.purpose), let seconds, seconds > remaining + 60 else { return nil }
        return wait
    }

    public mutating func renew() -> IPCResponse {
        guard let wait = renewWait, let v = s.visit, let door = v.door else { return .fail("That can't go on now.") }
        let w = GateState.Waiting(door: door, text: v.purpose, place: v.place, ready: now + wait, wait: wait, renewal: true)
        if wait > 0 { s.waiting = w } else { begin(w) }
        return .done()
    }

    /// The question after a visit. Any answer is fine, also none.
    public mutating func answer(_ text: String?) {
        guard let q = s.question else { return }
        s.question = nil
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        if q.kind == "answer" {
            guard let a = VisitAnswer(rawValue: text) else { return }
            if let i = s.file.sessions.lastIndex(where: { $0.id == q.id }) { s.file.sessions[i].answer = a }
        }
        log("answer", id: q.id, text: String(text.prefix(300)))
    }

    // MARK: notes for later

    public mutating func addNote(_ text: String) -> IPCResponse {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .fail("The note is empty.") }
        guard s.file.notes.count < 30 else { return .fail("There are 30 notes already. Tick some off first.") }
        s.file.notes.append(Note(id: "mac-\(UUID().uuidString.lowercased())", written_at: now, text: String(t.prefix(300))))
        return .done()
    }
    public mutating func tickNote(_ id: String) { s.file.notes.removeAll { $0.id == id } }

    // MARK: My page

    public mutating func addSite(_ text: String, to target: OwnPage.Target, filter: (String) -> Bool) -> IPCResponse {
        guard let site = OwnPage.site(from: text) else { return .fail("That isn't the address of a single site.") }
        let wanted = SiteLists.wanted(s.own)
        // Asked of the rules in force and of the wanted ones, so nothing slips through while a change waits.
        let category = [rules, wanted].map { sortSite(site: site, rules: $0) }.min { Self.order($0) < Self.order($1) }!
        if target != .closed {
            if filter(site) || category == .filtered { return .fail("The category filter closes this site everywhere. It can't be added.") }
            switch category {
            case .aimless, .streaming, .games: return .fail("\(site) is on the aimless list. It can't be added.")
            case .bypass: return .fail("\(site) is a way around the lists. It can't be added.")
            case .web: break
            default:
                if category == target.category { return .fail("\(site) is already there.") }
                return .fail("\(site) already has its own door.")
            }
        }
        if s.own.sites[target]?.contains(site) == true { return .fail("\(site) is already there.") }
        // These lists win over the doors, so a name that contains a door's site would close that door.
        if target.isClosedList, let d = wanted.list(.door_places).first(where: { ("." + $0.drop { $0 != ":" }.dropFirst()).hasSuffix("." + site) }) {
            return .fail("\(site) belongs to a door (\(d.drop { $0 != ":" }.dropFirst())), so it can't go on this list.")
        }
        s.own.sites[target, default: []].append(site)
        refused.forget(site)
        return changed("Added \(site): \(target.name)", stricter: target.isClosedList)
    }

    private static func order(_ c: SiteCategory) -> Int {
        (closedCategories + doorCategories).firstIndex(of: c) ?? 99
    }

    public mutating func removeSite(_ site: String, from target: OwnPage.Target) -> IPCResponse {
        guard s.own.sites[target]?.contains(site) == true else { return .fail("That isn't on the list.") }
        s.own.sites[target]?.removeAll { $0 == site }
        return changed("Removed \(site): \(target.name)", stricter: !target.isClosedList)
    }

    public mutating func addApp(_ id: String, name: String) -> IPCResponse {
        guard !id.isEmpty, id.count < 200, !id.contains(where: { $0.isWhitespace || $0 == ":" }) else { return .fail("That isn't a program.") }
        if id == SiteLists.chrome || SiteLists.maintenanceApps.contains(id) { return .fail("\(name) can't be open all the time.") }
        for r in [rules, SiteLists.wanted(s.own)] {
            let c = sortProgram(app: id, system: false, rules: r)
            if closedCategories.contains(c) { return .fail("\(name) is on a closed list. It can't be added.") }
            if c != .program { return .fail("\(name) is allowed already.") }
        }
        s.own.apps.append(.init(id: id, name: String(name.prefix(80))))
        return changed("Added \(name)", stricter: false)
    }
    public mutating func removeApp(_ id: String) -> IPCResponse {
        guard let app = s.own.apps.first(where: { $0.id == id }) else { return .fail("That isn't on the list.") }
        s.own.apps.removeAll { $0.id == id }
        return changed("Removed \(app.name)", stricter: true)
    }

    public mutating func addExtension(_ text: String) -> IPCResponse {
        guard let found = OwnPage.chromeExtension(from: text) else { return .fail("Paste the link of the extension's page in the Chrome Web Store.") }
        guard !s.own.extensions.contains(where: { $0.id == found.id }) else { return .fail("That extension is allowed already.") }
        s.own.extensions.append(found)
        return changed("Allowed the extension \(found.name)", stricter: false)
    }
    public mutating func removeExtension(_ id: String) -> IPCResponse {
        guard let found = s.own.extensions.first(where: { $0.id == id }) else { return .fail("That isn't on the list.") }
        s.own.extensions.removeAll { $0.id == id }
        return changed("Removed the extension \(found.name)", stricter: true)
    }

    /// The owner's document. It has to be behind the door "Mail, Docs and Sheets", so it opens nothing new.
    public mutating func setDocument(_ text: String) -> IPCResponse {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { s.own.document = nil; return .done("Removed.") }
        guard let url = URL(string: t), url.scheme == "https", t.count < 1000, let site = OwnPage.site(from: t),
              sortSite(site: site, rules: rules) == .mail else { return .fail("Paste the link of a document from Google Docs, Sheets or Drive.") }
        s.own.document = t
        return .done("Saved.")
    }

    private mutating func changed(_ what: String, stricter: Bool) -> IPCResponse {
        log("page", text: what)
        rulesSettled = false
        update()
        return .done(stricter || s.lockdown == nil ? "Done." : "Saved. It applies in \(rules.int(.loosening_h)) hours, because lock-down is on.")
    }

    /// "This is a mistake": a program that was just closed stays open until 04:00.
    public mutating func openToday(_ app: String, name: String) -> IPCResponse {
        guard access.app(app, system: false, window: true) == .unknown else { return .fail("That can't be opened for today.") }
        guard case .yes(let seconds, _) = mayOpen(Ask(now: now, today: today, tz: tz, device: .mac, online: false, known: known, rules: rules,
                                                     door: .mistake, category: .program)) else { return .fail("That can't be opened for today.") }
        s.file.sessions.append(Session(id: "mac-\(UUID().uuidString.lowercased())", day: today, kind: .mistake, state: .ended,
                                       started_at: now, place: app, granted_s: seconds ?? 0, beat_at: now))
        log("app", text: name)
        return .done()
    }

    // MARK: refused names

    public mutating func wasRefused(_ name: String) { if s.visit?.door != nil { refused.add(name, now: now) } }

    // MARK: ways out

    /// Everything off until the next 04:00. The daemon has checked the admin password.
    public mutating func turnOff() {
        finish("emergency off")
        s.waiting = nil; s.question = nil
        s.off_until = dayStart(date: addDays(dayOf(now: now, tz: tz), 1), tz: tz)
        log("off")
    }
    public mutating func turnOn(why: String = "by hand") {
        guard s.off_until != nil else { return }
        s.off_until = nil
        log("on", text: why)
    }

    public mutating func lockDown(user: String) -> IPCResponse {
        guard s.lockdown == nil else { return .fail("Lock-down is on already.") }
        s.lockdown = .init(user: user, since: now, ends: nil)
        log("lockdown")
        return .done("Lock-down is on. Looser changes now wait \(rules.int(.loosening_h)) hours.")
    }
    public mutating func endLockDown() -> IPCResponse {
        guard s.lockdown != nil else { return .fail("Lock-down is off.") }
        guard s.lockdown?.ends == nil else { return .fail("It's ending already.") }
        let end = now + rules.int(.loosening_h) * 3600
        s.lockdown?.ends = end
        return .done("Lock-down ends in \(rules.int(.loosening_h)) hours. You can keep it on until then.")
    }
    public mutating func keepLockDown() { s.lockdown?.ends = nil }

    /// At once, or after 24 hours while lock-down is on.
    public mutating func uninstall() -> IPCResponse {
        guard s.uninstall_at == nil else { return .fail("It's going already.") }
        s.uninstall_at = now + (s.lockdown == nil ? 0 : rules.int(.loosening_h) * 3600)
        log("uninstall")
        return .done(s.lockdown == nil ? "Intent Mode is being removed." : "Intent Mode is removed in \(rules.int(.loosening_h)) hours. You can cancel until then.")
    }
    public mutating func cancelUninstall() { s.uninstall_at = nil }
    public var uninstallIsDue: Bool { s.uninstall_at.map { now >= $0 } ?? false }

    public mutating func setAnchor(_ a: Anchor) { s.anchor = a }
    public mutating func noteUpdate(_ version: String) { log("update", text: version) }

    // MARK: what the screen shows

    private var bookIsEmpty: Bool { !rules.list(.door_places).contains { $0.hasPrefix("book:") } }

    private func button(_ door: Door) -> Status.DoorButton? {
        if door == .book && bookIsEmpty { return nil }
        guard case .yes(let seconds, _) = ask(door), let seconds, seconds >= 60 else { return nil }
        let left = secondsLeft(known: known, today: today, kind: door, now: now, rules: rules)
        var detail = spoken(seconds)
        switch door {
        case .claude: detail += " · \(spoken(left)) left today"
        case .chess: detail = "\(spoken(left)) left today"
        case .book: detail += " · \(rules.int(.book_per_day) - timesOpened(known: known, today: today, kind: .book)) left today"
        case .reselling: detail = "until \(rules.time(.reselling_to))"
        default: break
        }
        return .init(id: door.rawValue, name: Self.name(door), detail: detail)
    }

    private func wait(_ door: Door) -> Int? {
        let long = String(repeating: "wait ", count: 20)
        if case .yes(_, let wait) = ask(door, text: long) { return wait }
        return nil
    }

    private func pages(_ v: GateState.Visit) -> [Launch] {
        let chrome = SiteLists.chrome
        guard let door = v.door else { return [Launch("com.apple.systempreferences")] }
        switch door {
        case .claude: return [Launch("com.anthropic.claudefordesktop", ["https://claude.ai"])]
        case .mail: return [Launch(chrome, [v.document ? s.own.document : nil].compactMap { $0 } + (v.document ? [] : ["https://mail.google.com"]))]
        case .japanese: return [Launch(chrome, ["https://jpdb.io"])]
        case .book: return [Launch(chrome, rules.list(.door_places).first { $0.hasPrefix("book:") }.map { ["https://" + $0.dropFirst(5)] } ?? [])]
        case .chess: return [Launch(chrome, ["https://www.chess.com"])]
        case .exception: return [Launch(chrome, v.place.map { ["https://" + $0] } ?? [])]
        case .something_else, .urgent: return [Launch(chrome, ["https://www.google.com"])]
        default: return [Launch(chrome)]
        }
    }

    public func status() -> Status {
        var st = Status()
        st.notes = openNotes(known: known)
        st.lockdown = s.lockdown != nil
        st.lockdownEndsIn = s.lockdown?.ends.map { max(0, $0 - now) }
        st.uninstallIn = s.uninstall_at.map { max(0, $0 - now) }
        st.hasDocument = s.own.document != nil
        if s.off_until != nil { st.state = "off"; st.offUntil = ExchangeTimes.dayStart; return st }

        st.question = s.question.map { .init(kind: $0.kind, purpose: $0.purpose) }
        st.urgentWait = wait(.urgent) ?? 0
        if let w = s.waiting, !(w.renewal && s.visit != nil) {
            st.waiting = .init(door: w.door.rawValue, name: Self.name(w.door), text: w.text, readyIn: max(0, w.ready - now), needsTap: w.wait > Self.opensByItself)
        }
        if let v = s.visit {
            st.state = "open"
            let left = remaining
            let metered = v.door.map { meter(of: $0) != nil } ?? false
            var open = Status.Open(id: v.id, door: v.door?.rawValue ?? "maintenance", name: v.name, purpose: v.place ?? v.purpose, remaining: left,
                                   warning: left <= Self.warning, paused: metered && !(idle < Self.inUse || playing))
            open.renewWait = renewWait
            if let w = s.waiting, w.renewal { open.renewsIn = max(0, w.ready - now) }
            if idle >= Self.idleEnd - 60 && !playing { open.idleEndsIn = max(0, Self.idleEnd - idle) }
            if now - v.started < 15 && !v.renewed { open.launch = pages(v) }
            st.open = open
            return st
        }
        st.doors = Self.fixedDoors.compactMap(button)
        if !isNight && maintenanceLeft > 0 {
            st.maintenance = .init(id: "maintenance", name: "Maintenance", detail: "\(Self.maintenanceMin) min · \(maintenanceLeft) left this week")
        }
        st.elseWait = wait(.something_else)
        if case .yes(_, let wait) = ask(.exception, text: String(repeating: "a", count: 40), place: "youtube.com") { st.exceptionWait = wait }
        if isNight { st.line = "Closed for the night until \(rules.time(.computers_open)). Mail and documents stay open." }
        else {
            let used = s.file.sessions.filter { $0.day == today && $0.kind != .mistake }.reduce(0) { $0 + $1.used_s }
            st.line = used < 60 ? "" : "Today: \(spoken(used))"
        }
        return st
    }

    public mutating func page() -> MyPage {
        var p = MyPage()
        let r = rules
        func waits(_ field: RuleName, _ value: String) -> Int? {
            s.pending.first { $0.field == field && $0.value == .text(value) }.map { max(0, $0.since + r.int(.loosening_h) * 3600 - now) }
        }
        p.document = s.own.document
        var ours = Set(s.own.apps.map(\.id) + s.own.extensions.map { "extension:\($0.id)" })
        for t in OwnPage.Target.allCases {
            let prefix = t.category.map { $0.rawValue + ":" } ?? "site:"
            let field: RuleName = t == .everywhere ? .tools : t.isClosedList ? .closed : .door_places
            let mine = s.own.sites[t] ?? []
            var sites = mine.sorted().map { MyPage.Entry(id: $0, name: $0, opensIn: waits(field, prefix + $0)) }
            if field == .closed {
                // Taken off the list, but closed until the wait is over.
                sites += s.pending.compactMap { w in
                    guard w.field == .closed, case .text(let v) = w.value, v.hasPrefix(prefix) else { return nil }
                    let site = String(v.dropFirst(prefix.count))
                    return .init(id: site, name: site, opensIn: waits(.closed, v))
                }
            }
            ours.formUnion(mine.map { prefix + $0 })
            p.groups.append(.init(id: t.rawValue, name: t.name, sites: sites))
        }
        p.apps = s.own.apps.map { .init(id: $0.id, name: $0.name, opensIn: waits(.tools, $0.id)) }
        p.extensions = s.own.extensions.map { .init(id: $0.id, name: $0.name, opensIn: waits(.tools, "extension:\($0.id)")) }
        p.refused = refused.list(now: now)
        if let d = lastDoor, let t = OwnPage.Target(rawValue: d.rawValue) { p.refusedDoor = t.rawValue; p.refusedDoorName = t.name }
        p.places = SiteLists.exceptionPlaces(s.own).map { .init(id: $0.id, name: $0.name) }
        let others = s.pending.filter { w in
            if case .text(let v) = w.value, w.field == .closed || ours.contains(v) { return false }
            return true
        }
        p.updateRules = others.count
        p.updateRulesIn = others.map { max(0, $0.since + r.int(.loosening_h) * 3600 - now) }.min()
        return p
    }
}
