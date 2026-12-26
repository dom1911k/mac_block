import Foundation

/// The setting that holds the daily minutes of a door, if it has a meter.
public func meter(of door: Door) -> RuleName? {
    switch door {
    case .aimless: return .aimless_min
    case .chess: return .chess_min
    case .claude: return .claude_min
    case .marketplaces: return .marketplaces_min
    default: return nil
    }
}

private func sessions(_ known: Known, _ today: String, _ kind: Door) -> [Session] {
    known.values.flatMap { $0.sessions }.filter { $0.day == today && $0.kind == kind }
}

/// Seconds used today, on all devices together.
public func usedSeconds(known: Known, today: String, kind: Door) -> Int { sessions(known, today, kind).reduce(0) { $0 + $1.used_s } }

/// How often a door was really opened today, on all devices together. Cancelled ones don't count.
public func timesOpened(known: Known, today: String, kind: Door) -> Int {
    sessions(known, today, kind).filter { $0.wasOpened }.count
}

/// An evening sit counts from the moment it's long enough.
public func hasEveningSit(sits: [Sit], today: String, now: Moment) -> Bool {
    sits.contains { $0.evening && $0.day == today && $0.counts_at <= now }
}

/// Today's minutes of a meter, in seconds. Aimless time has a first share, and the rest after an evening sit.
public func allowedSeconds(known: Known, today: String, kind: Door, now: Moment, rules: Rules) -> Int {
    guard let name = meter(of: kind) else { return 0 }
    let full = rules.int(name)
    let sat = kind != .aimless || hasEveningSit(sits: known[.phone]?.sits ?? [], today: today, now: now)
    return 60 * (sat ? full : min(rules.int(.share_min), full))
}

public func secondsLeft(known: Known, today: String, kind: Door, now: Moment, rules: Rules) -> Int {
    max(0, allowedSeconds(known: known, today: today, kind: kind, now: now, rules: rules) - usedSeconds(known: known, today: today, kind: kind))
}

/// An open session that still shows signs of life. The distance counts both ways: a wrong clock can't keep one open forever.
public func isLive(session: Session, now: Moment) -> Bool { session.state == .open && abs(now - session.beat_at) < ExchangeTimes.releaseS }

private func freshClaim(_ s: Session, _ now: Moment) -> Bool {
    guard s.state == .claimed, let at = s.claimed_at else { return false }
    return abs(now - at) < ExchangeTimes.claimValidS
}

/// Whether another device keeps this one from starting: it has a live session, or a claim that comes first.
public func takenElsewhere(known: Known, device: Device, kind: Door, now: Moment) -> Bool {
    let mine = known[device]?.sessions.first { $0.kind == kind && freshClaim($0, now) }
    return known.values.filter { $0.device != device }.contains { f in
        f.sessions.filter { $0.kind == kind }.contains { s in
            if isLive(session: s, now: now) { return true }
            guard freshClaim(s, now) else { return false }
            guard let mine else { return true }
            let gap = s.claimed_at! - mine.claimed_at!
            return gap < 0 || (gap == 0 && f.device.rawValue < device.rawValue)
        }
    }
}

/// A countdown runs while the place is on screen and the device is in use, or a video plays.
public func counts(visible: Bool, in_use: Bool, playing: Bool) -> Bool { (visible && in_use) || playing }

/// Brings a device's own open session up to date. After a gap (lid closed, battery empty) it ends,
/// a minute before the others stop waiting for it.
public func beat(session: Session, seconds: Int, now: Moment) -> Session {
    guard session.state == .open else { return session }
    var s = session
    s.used_s = min(session.granted_s, session.used_s + seconds)
    if s.used_s >= session.granted_s || now - session.beat_at >= ExchangeTimes.ownGapS { s.state = .ended }
    s.beat_at = now
    return s
}

public struct Activity: Codable { public var from: Moment, to: Moment }

/// When today's evening sit reached the threshold, or nil. All meditation activity after 17:00 counts together, overlaps once.
public func eveningSitAt(activity: [Activity], today: String, tz: TimeZone, rules: Rules) -> Moment? {
    var missing = rules.int(.sit_min) * 60
    var reached = localTime(date: today, time: rules.time(.evening_from), tz: tz)
    for a in activity.sorted(by: { $0.from < $1.from }) {
        let from = max(a.from, reached)
        if a.to <= from { continue }
        if a.to - from >= missing {
            let at = from + missing
            let clock = local(at, tz)
            return clock.date == today && clock.seconds <= guardSeconds(rules.time(.last_start)) ? at : nil
        }
        missing -= a.to - from
        reached = a.to
    }
    return nil
}

/// "I sat without the phone": the same rule, with the sit lasting from the tap for as long as the threshold.
public func tappedSitAt(tapped_at: Moment, today: String, tz: TimeZone, rules: Rules) -> Moment? {
    eveningSitAt(activity: [Activity(from: tapped_at, to: tapped_at + rules.int(.sit_min) * 60)], today: today, tz: tz, rules: rules)
}
