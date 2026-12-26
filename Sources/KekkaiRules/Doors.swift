import Foundation

// MARK: what an app or site is

/// Strictest first: a place on two lists counts as the first one.
public let closedCategories: [SiteCategory] = [.filtered, .bypass, .aimless, .streaming, .games, .chess, .marketplace, .shopping]
public let doorCategories: [SiteCategory] = [.claude, .mail, .japanese, .book, .bass_check]

private func onList(_ list: [String], _ category: SiteCategory, _ place: String, site: Bool) -> Bool {
    let prefix = category.rawValue + ":"
    return list.contains { entry in
        guard entry.hasPrefix(prefix) else { return false }
        let name = entry.dropFirst(prefix.count)
        return name == place || (site && place.hasSuffix("." + name))
    }
}

/// Sorts an app on the phone. A new app is open unless it's a browser or on a list. Names are never guessed from.
public func sortApp(app: String, system: Bool, browser: String?, rules: Rules) -> SiteCategory {
    if system { return .system }
    if rules.list(.tools).contains(app) { return .tool }
    let closed = rules.list(.closed)
    if let c = closedCategories.first(where: { onList(closed, $0, app, site: false) }) { return c }
    if let browser { return browser == "chrome" ? .web : .other_browser }
    return .open
}

/// Sorts a program on a computer. Closed lists come first, so nothing on them can be made a tool.
public func sortProgram(app: String, system: Bool, rules: Rules) -> SiteCategory {
    let closed = rules.list(.closed)
    if let c = closedCategories.first(where: { onList(closed, $0, app, site: false) }) { return c }
    if system { return .system }
    if rules.list(.tools).contains(app) { return .tool }
    let places = rules.list(.door_places)
    return doorCategories.first { onList(places, $0, app, site: false) } ?? .program
}

/// Sorts a site, on any device. Subdomains count as the site.
public func sortSite(site: String, rules: Rules) -> SiteCategory {
    let closed = rules.list(.closed), places = rules.list(.door_places)
    return closedCategories.first { onList(closed, $0, site, site: true) }
        ?? doorCategories.first { onList(places, $0, site, site: true) } ?? .web
}

/// Whether an app or site may be on screen while a door is open. `chosen` is the one place it was opened for, or "web".
public func mayStay(door: Door, chosen: String?, place: String, category: SiteCategory, rules: Rules) -> Bool {
    if [.system, .tool, .open].contains(category) { return true }
    return rules.list(.door_opens).contains("\(door.rawValue):\(category.rawValue)") && (chosen == nil || chosen == "web" || chosen == place)
}

/// A door that opens by itself beside an open one, or nil: "Claude and coding" during a planned session.
public func sideDoor(door: Door, category: SiteCategory, rules: Rules) -> Door? {
    Door.allCases.first { rules.list(.side_doors).contains("\(door.rawValue):\($0.rawValue)") && rules.list(.door_opens).contains("\($0.rawValue):\(category.rawValue)") }
}

/// A link that opens in a Custom Tab on the phone.
public func customTab(from_payment_app: Bool, site: String, category: SiteCategory, rules: Rules) -> Answer {
    if [.filtered, .bypass, .aimless, .streaming].contains(category) { return .no(.not_behind_this_door) }
    if rules.list(.tab_places).contains(where: { site == $0 || site.hasSuffix("." + $0) }) { return .yes(seconds: nil, wait_s: 0) }
    return from_payment_app ? .yes(seconds: rules.int(.payment_page_min) * 60, wait_s: 0) : .no(.not_behind_this_door)
}

// MARK: opening a door

public enum Why: String, Codable {
    case not_on_this_device, not_behind_this_door, closed_at_night, outside_window, too_late, used_up, limit_reached
    case open_elsewhere, no_connection, no_sync, file_missing, history_not_loaded, history_lost, text_too_short, aimless_is_open
    case no_plan, too_early, expired
}

/// `seconds` is how long it stays open. Nil: no limit.
public enum Answer: Equatable, Encodable {
    case yes(seconds: Int?, wait_s: Int)
    case no(Why)

    public var isOpen: Bool { if case .yes = self { return true }; return false }

    private enum Keys: String, CodingKey { case open, wait_s, seconds, why }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(isOpen, forKey: .open)
        switch self {
        case .yes(let seconds, let wait):
            try c.encode(wait, forKey: .wait_s)
            try c.encodeIfPresent(seconds, forKey: .seconds)
        case .no(let why): try c.encode(why, forKey: .why)
        }
    }
}

public struct Ask {
    public var now: Moment
    /// The guard day (see currentDay) and the time zone.
    public var today: String
    public var tz: TimeZone
    public var device: Device
    /// Whether the other files could be read just now. False without sync, signed out, or with an expired sign-in.
    public var online: Bool
    public var known: Known
    public var rules: Rules
    public var door: Door
    public var category: SiteCategory
    public var text: String?
    public var plan: String?
    public var place: String?

    public init(now: Moment, today: String, tz: TimeZone, device: Device, online: Bool, known: Known, rules: Rules,
                door: Door, category: SiteCategory, text: String? = nil, plan: String? = nil, place: String? = nil) {
        self.now = now; self.today = today; self.tz = tz; self.device = device; self.online = online; self.known = known
        self.rules = rules; self.door = door; self.category = category; self.text = text; self.plan = plan; self.place = place
    }
}

private func enoughWords(_ text: String, _ least: Int) -> Bool { text.split(whereSeparator: { $0.isWhitespace }).count >= least }
private func enoughChars(_ text: String, _ least: Int) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count >= least
}

/// Whether another device may have used minutes today that nobody else knows about.
private func mayHideMinutes(_ a: Ask) -> Bool {
    a.known[a.device]?.missing.contains { $0.day == a.today } == true
        || a.known.values.contains { $0.device != a.device && $0.lost_day == a.today }
}

/// Whether sync was ever set up on this device. The number of its own file says so: 0 until the first upload.
private func syncWasSetUp(_ a: Ask) -> Bool {
    guard let own = a.known[a.device] else { return true }
    return own.seq > 0 || own.lost_day != nil
}

/// Whether a computer is closed at this hour for this door.
public func closedAtNight(door: Door, now: Moment, tz: TimeZone, rules: Rules) -> Bool {
    if [.mail, .urgent, .exception, .mistake].contains(door) { return false }
    let s = local(now, tz).seconds
    return s >= guardSeconds(rules.time(.computers_close)) || s < guardSeconds(rules.time(.computers_open))
}

/// The one question behind every button: may this open now, after what wait, and for how long?
public func mayOpen(_ ask: Ask) -> Answer {
    let (door, device, now, today, rules, known) = (ask.door, ask.device, ask.now, ask.today, ask.rules, ask.known)
    let computer = device != .phone
    let clock = local(now, ask.tz)
    let close = guardSeconds(rules.time(.computers_close))

    if !rules.list(.door_devices).contains("\(door.rawValue):\(device.rawValue)") { return .no(.not_on_this_device) }
    if !rules.list(.door_opens).contains("\(door.rawValue):\(ask.category.rawValue)") { return .no(.not_behind_this_door) }

    let allNight = [.mail, .urgent, .exception, .mistake].contains(door)
    if computer && closedAtNight(door: door, now: now, tz: ask.tz, rules: rules) { return .no(.closed_at_night) }
    /// On a computer everything else ends at 23:00.
    func until(_ seconds: Int, _ wait: Int = 0) -> Answer { .yes(seconds: computer && !allNight ? min(seconds, close - clock.seconds) : seconds, wait_s: wait) }

    /// Only a computer whose sync has worked before waits longer.
    let syncBroken = computer && !ask.online && syncWasSetUp(ask)
    let opened = timesOpened(known: known, today: today, kind: door)
    let text = ask.text ?? ""

    if meter(of: door) != nil {
        guard let own = known[device] else { return .no(.history_not_loaded) }
        // Without a number it never had contact: it can't know yet whether there is a history.
        if own.lost_day == today { return .no(own.seq > 0 ? .history_lost : .history_not_loaded) }
    }

    switch door {
    case .aimless, .chess, .claude, .marketplaces:
        if door == .aimless && computer && !ask.online { return .no(syncBroken ? .no_connection : .no_sync) }
        if door == .aimless && ask.online && mayHideMinutes(ask) { return .no(.file_missing) }
        if (door == .aimless || door == .marketplaces) && clock.seconds > guardSeconds(rules.time(.last_start)) { return .no(.too_late) }
        let left = secondsLeft(known: known, today: today, kind: door, now: now, rules: rules)
        if left <= 0 { return .no(.used_up) }
        if (door == .aimless || door == .chess) && takenElsewhere(known: known, device: device, kind: door, now: now) { return .no(.open_elsewhere) }
        return until(door == .claude ? min(left, rules.int(.claude_visit_min) * 60) : left)

    case .japanese: return until(rules.int(.japanese_visit_min) * 60)
    case .mail: return until(rules.int(.mail_visit_min) * 60)
    case .book: return opened >= rules.int(.book_per_day) ? .no(.limit_reached) : until(rules.int(.book_visit_min) * 60)
    case .bass_check: return opened >= rules.int(.bass_check_per_day) ? .no(.limit_reached) : until(rules.int(.bass_check_visit_min) * 60)

    case .reselling:
        let left = resellingSecondsLeft(now: now, tz: ask.tz, rules: rules)
        return left > 0 ? until(left) : .no(.outside_window)

    case .something_else:
        if computer ? !enoughWords(text, rules.int(.purpose_words)) : !enoughChars(text, rules.int(.reason_chars)) { return .no(.text_too_short) }
        let wait = step(rules.steps(.visit_waits_s), opened)
        return until(60 * rules.int(computer ? .visit_computer_min : .visit_phone_min), syncBroken ? max(wait, rules.int(.offline_visit_wait_s)) : wait)

    case .urgent:
        return .yes(seconds: 60 * rules.int(computer ? .urgent_computer_min : .urgent_phone_min), wait_s: step(rules.steps(.urgent_waits_s), opened))

    case .exception:
        if !enoughChars(text, rules.int(.reason_chars)) { return .no(.text_too_short) }
        var aimless = ask
        aimless.door = .aimless
        if mayOpen(aimless).isOpen { return .no(.aimless_is_open) }
        let wait = step(rules.steps(.exception_waits_s), opened)
        let slow = clock.seconds >= guardSeconds(rules.time(.exception_late_from)) || syncBroken
        return .yes(seconds: rules.int(.exception_min) * 60, wait_s: slow ? max(wait, rules.int(.exception_least_wait_s)) : wait)

    case .mistake:   // "This is a mistake": until the next 04:00.
        return .yes(seconds: dayStart(date: addDays(dayOf(now: now, tz: ask.tz), 1), tz: ask.tz) - now, wait_s: 0)

    case .planned:
        guard let plan = allPlans(known).first(where: { $0.id == ask.plan }), plan.device == device, !wasUsed(known, plan) else { return .no(.no_plan) }
        if plan.film != nil ? plan.film != ask.place || ask.category != .streaming : ask.category == .streaming { return .no(.not_behind_this_door) }
        if planStart(plan, ask.tz) > now { return .no(.too_early) }
        if isOver(plan, now, ask.tz, rules) { return .no(.expired) }
        let week = mondayOf(today)
        var used = 0
        for s in known.values.flatMap({ $0.sessions }) where s.kind == .planned && s.wasOpened && mondayOf(s.day) == week { used += 1 }
        if opened >= rules.int(.plans_per_day) || used >= rules.int(.plans_per_week) { return .no(.limit_reached) }
        return until(plan.minutes * 60)
    }
}

/// Seconds until the reselling window closes. 0 when it's closed.
public func resellingSecondsLeft(now: Moment, tz: TimeZone, rules: Rules) -> Int {
    let clock = local(now, tz)
    let end = guardSeconds(rules.time(.reselling_to))
    guard clock.weekday == rules.int(.reselling_weekday), clock.seconds >= guardSeconds(rules.time(.reselling_from)), clock.seconds < end else { return 0 }
    return end - clock.seconds
}

/// The last look before an aimless or chess session opens, five seconds after the claim was uploaded.
public func settleClaim(_ ask: Ask, claimed_at: Moment) -> Answer {
    let mine = ask.known[ask.device]?.sessions.contains { $0.kind == ask.door && $0.state == .claimed && $0.claimed_at == claimed_at } ?? false
    if !mine || ask.now - claimed_at >= ExchangeTimes.claimValidS { return .no(.expired) }
    return mayOpen(ask)
}

// MARK: planned sessions

private func allPlans(_ known: Known) -> [Plan] { known.values.flatMap { $0.plans } }
private func planStart(_ p: Plan, _ tz: TimeZone) -> Moment { localTime(date: p.date, time: p.start, tz: tz) }
private func isOver(_ p: Plan, _ now: Moment, _ tz: TimeZone, _ rules: Rules) -> Bool { now - planStart(p, tz) > rules.int(.plan_slip_min) * 60 }
private func wasUsed(_ known: Known, _ p: Plan) -> Bool {
    known.values.contains { $0.sessions.contains { $0.plan == p.id && $0.wasOpened } }
}

public enum PlanProblem: String, Codable { case no_purpose, too_soon, bad_length, not_on_this_device, day_taken, week_full }

/// What's wrong with a new plan, or nil when it's fine. Used and upcoming plans count, expired ones don't.
public func planProblem(plan: Plan, known: Known, tz: TimeZone, now: Moment, rules: Rules) -> PlanProblem? {
    if plan.purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .no_purpose }
    if planStart(plan, tz) - now < rules.int(.plan_ahead_h) * 3600 { return .too_soon }
    if plan.minutes < rules.int(.plan_least_min) || plan.minutes > rules.int(plan.film != nil ? .film_most_min : .plan_most_min) { return .bad_length }
    if plan.film == nil && plan.device == .phone { return .not_on_this_device }
    func dayFor(_ p: Plan) -> String { dayOf(now: planStart(p, tz), tz: tz) }
    let days = allPlans(known).filter { $0.id != plan.id && (wasUsed(known, $0) || !isOver($0, now, tz, rules)) }.map(dayFor)
    if days.filter({ $0 == dayFor(plan) }).count >= rules.int(.plans_per_day) { return .day_taken }
    if days.filter({ mondayOf($0) == mondayOf(dayFor(plan)) }).count >= rules.int(.plans_per_week) { return .week_full }
    return nil
}
