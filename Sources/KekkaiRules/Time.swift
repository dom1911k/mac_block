import Foundation

// The shared rules of all Kekkai guards, in Swift. Everything here is pure: the same input gives the
// same answer. The same test cases (contract/cases) run in every language, see ContractTests.swift.

/// A moment in whole seconds. In JSON: 2031-01-06T19:04:10Z.
public struct Moment: Hashable, Comparable, Codable, CustomStringConvertible {
    public var seconds: Int

    public init(_ seconds: Int) { self.seconds = seconds }
    public init(_ date: Date) { seconds = Int(date.timeIntervalSince1970.rounded(.down)) }

    public init?(iso s: String) {
        let u = Array(s.utf8)
        guard u.count == 20, u[10] == 0x54, u[13] == 0x3A, u[16] == 0x3A, u[19] == 0x5A,
              let day = dayNumber(String(s.prefix(10))) else { return nil }
        func two(_ i: Int) -> Int? {
            guard (0x30...0x39).contains(u[i]), (0x30...0x39).contains(u[i + 1]) else { return nil }
            return Int(u[i] - 0x30) * 10 + Int(u[i + 1] - 0x30)
        }
        guard let h = two(11), let m = two(14), let sec = two(17), h < 24, m < 60, sec < 60 else { return nil }
        seconds = day * 86400 + h * 3600 + m * 60 + sec
    }

    public var description: String {
        let t = floorMod(seconds, 86400)
        return "\(dateString(floorDiv(seconds, 86400)))T\(pad(t / 3600)):\(pad(t / 60 % 60)):\(pad(t % 60))Z"
    }
    public var date: Date { Date(timeIntervalSince1970: Double(seconds)) }

    public static func < (a: Moment, b: Moment) -> Bool { a.seconds < b.seconds }
    public static func + (a: Moment, s: Int) -> Moment { Moment(a.seconds + s) }
    public static func - (a: Moment, b: Moment) -> Int { a.seconds - b.seconds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let m = Moment(iso: try c.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a time")
        }
        self = m
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}

/// The fixed times of the exchange between devices.
public enum ExchangeTimes {
    public static let dayStart = "04:00"
    public static let dayLeastH = 20
    public static let claimCheckS = 5
    public static let claimValidS = 180
    public static let beatS = 60
    public static let ownGapS = 120
    public static let releaseS = 180
    public static let keepDays = 7
}

// MARK: calendar dates, written 2031-01-07

func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
func floorMod(_ a: Int, _ b: Int) -> Int { a - floorDiv(a, b) * b }
func pad(_ n: Int, _ width: Int = 2) -> String { String(repeating: "0", count: max(0, width - String(n).count)) + String(n) }

/// Days since 1 January 1970, or nil when there is no such date.
func dayNumber(_ s: String) -> Int? {
    let u = Array(s.utf8)
    guard u.count == 10, u[4] == 0x2D, u[7] == 0x2D else { return nil }
    var n = [0, 0, 0]
    for (i, r) in [0..<4, 5..<7, 8..<10].enumerated() {
        for j in r {
            guard (0x30...0x39).contains(u[j]) else { return nil }
            n[i] = n[i] * 10 + Int(u[j] - 0x30)
        }
    }
    guard (1...12).contains(n[1]), (1...31).contains(n[2]) else { return nil }
    let y = n[1] <= 2 ? n[0] - 1 : n[0]
    let era = floorDiv(y, 400), yoe = y - era * 400
    let doy = (153 * (n[1] + (n[1] > 2 ? -3 : 9)) + 2) / 5 + n[2] - 1
    let day = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    return dateString(day) == s ? day : nil   // 30 February comes back as another date
}

func dateString(_ days: Int) -> String {
    let z = days + 719468
    let era = floorDiv(z, 146097), doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let m = mp < 10 ? mp + 3 : mp - 9
    return "\(pad(yoe + era * 400 + (m <= 2 ? 1 : 0), 4))-\(pad(m))-\(pad(doy - (153 * mp + 2) / 5 + 1))"
}

public func addDays(_ date: String, _ days: Int) -> String { dayNumber(date).map { dateString($0 + days) } ?? date }

/// Monday is 1, Sunday is 7.
public func weekday(_ date: String) -> Int { floorMod((dayNumber(date) ?? 0) + 3, 7) + 1 }

public func mondayOf(_ date: String) -> String { addDays(date, 1 - weekday(date)) }

// MARK: local time

/// Seconds of the day, counted from 04:00, so 01:00 is later than 23:00. Takes 23:00 or 23:00:00.
public func guardSeconds(_ time: String) -> Int {
    let p = time.split(separator: ":").map { Int($0) ?? 0 }
    let s = (p.first ?? 0) * 3600 + (p.count > 1 ? p[1] : 0) * 60 + (p.count > 2 ? p[2] : 0)
    return floorMod(s - 4 * 3600, 86400)
}

private func offset(_ tz: TimeZone, _ seconds: Int) -> Int { tz.secondsFromGMT(for: Date(timeIntervalSince1970: Double(seconds))) }

/// The local clock of a moment: date, weekday (Monday is 1), and seconds since 04:00.
public func local(_ now: Moment, _ tz: TimeZone) -> (date: String, weekday: Int, seconds: Int) {
    let t = now.seconds + offset(tz, now.seconds)
    let date = dateString(floorDiv(t, 86400))
    return (date, weekday(date), floorMod(floorMod(t, 86400) - 4 * 3600, 86400))
}

/// The moment a local date and time happens. A time skipped by the clock change counts as the moment after the gap.
public func localTime(date: String, time: String, tz: TimeZone) -> Moment {
    let p = time.split(separator: ":").map { Int($0) ?? 0 }
    let wanted = (dayNumber(date) ?? 0) * 86400 + (p.first ?? 0) * 3600 + (p.count > 1 ? p[1] : 0) * 60
    let first = wanted - offset(tz, wanted)
    let second = wanted - offset(tz, first)
    return Moment(second + offset(tz, second) == wanted ? second : max(first, second))
}

/// The date a moment belongs to. 04:00 to 03:59 is one day.
public func dayOf(now: Moment, tz: TimeZone) -> String {
    let l = local(now, tz)
    return l.seconds >= 20 * 3600 ? addDays(l.date, -1) : l.date
}

public func dayStart(date: String, tz: TimeZone) -> Moment { localTime(date: date, time: ExchangeTimes.dayStart, tz: tz) }

/// The guard day, and the moment it began.
public struct Day: Codable, Equatable {
    public var date: String
    public var began_at: Moment
    public init(date: String, began_at: Moment) { self.date = date; self.began_at = began_at }
}

/// The guard day a device is in. `own` is the day it was in before, `phone` the one in phone.json.
/// The day never goes backwards, and a new one begins at the earliest 20 hours after the last.
/// A day that began in the future came from a wrong clock and is ignored.
public func currentDay(own: Day?, phone: Day?, tz: TimeZone, now: Moment) -> Day {
    var last: Day?
    for d in [phone, own].compactMap({ $0 }) where d.began_at <= now && (last == nil || d.date > last!.date) { last = d }
    let date = dayOf(now: now, tz: tz)
    guard let last else { return Day(date: date, began_at: dayStart(date: date, tz: tz)) }
    let earliest = last.began_at + ExchangeTimes.dayLeastH * 3600
    if date <= last.date || now < earliest { return last }
    return Day(date: date, began_at: max(dayStart(date: date, tz: tz), earliest))
}

/// Where the guard's own clock was last set. `elapsed_s` is the time since the computer started, `boot` names that start.
public struct Anchor: Codable, Equatable {
    public var time: Moment
    public var elapsed_s: Int
    public var boot: String
    public init(time: Moment, elapsed_s: Int, boot: String) { self.time = time; self.elapsed_s = elapsed_s; self.boot = boot }
}

/// The guard's own clock. Changing the clock in the settings does nothing until the computer restarts.
public func trustedNow(anchor: Anchor?, elapsed_s: Int, boot: String, device_clock: Moment) -> Moment {
    guard let a = anchor else { return device_clock }
    if a.boot == boot { return a.time + (elapsed_s - a.elapsed_s) }
    // After a restart only the computer's clock is left, but never earlier than the last known time.
    return max(device_clock, a.time)
}
