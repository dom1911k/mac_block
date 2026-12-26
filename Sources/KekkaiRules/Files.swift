import Foundation

// MARK: reading and writing. Everything from Drive is checked, because it can be edited by hand.

/// FNV-1a (32 bit) over the UTF-8 bytes. It shows changes made by hand. It is not a secret.
public func checkOf(text: String) -> String {
    var h: UInt32 = 0x811c_9dc5
    for byte in text.utf8 { h = (h ^ UInt32(byte)) &* 0x0100_0193 }
    let hex = String(h, radix: 16)
    return String(repeating: "0", count: 8 - hex.count) + hex
}

/// The text of a file: JSON that begins with a check of everything after it.
public func writeFile(_ file: DeviceFile) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let rest = String(String(decoding: try encoder.encode(file), as: UTF8.self).dropFirst())
    return "{\"check\":\"\(checkOf(text: rest))\",\(rest)"
}

/// One device's file, or nil when it can't be used: then the last good copy stays. Unknown fields and
/// sessions of an unknown kind are left out, so a newer guard doesn't break an older one.
public func parseFile(text: String, device: Device) -> DeviceFile? {
    guard text.range(of: #"^\{"check":"[0-9a-f]{8}","#, options: .regularExpression) != nil,
          checkOf(text: String(text.dropFirst(20))) == text.dropFirst(10).prefix(8),
          var raw = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
          raw["app"] as? String == "kekkai-sync", raw["device"] as? String == device.rawValue,
          let all = raw["sessions"] as? [[String: Any]] else { return nil }
    raw["sessions"] = all.filter { ($0["kind"] as? String).flatMap(Door.init) != nil }.map { s in
        var s = s
        if (s["answer"] as? String).flatMap(VisitAnswer.init) == nil { s["answer"] = nil }
        return s
    }
    raw["seen"] = (raw["seen"] as? [String: Any])?.filter { Device(rawValue: $0.key) != nil } ?? raw["seen"]
    if device != .phone { for k in ["tz", "day", "sits", "policy"] { raw[k] = nil } }
    guard let data = try? JSONSerialization.data(withJSONObject: raw),
          let f = try? JSONDecoder().decode(DeviceFile.self, from: data), isSound(f) else { return nil }
    return f
}

private func isSound(_ f: DeviceFile) -> Bool {
    /// The upper bound keeps a number typed in by hand from being too big to count on from.
    var numbers: [Int] = [f.contract, f.seq, f.policy_seen, f.policy?.version ?? 0]
    var texts: [String] = [f.guard_version] + f.notes_done
    var dates: [String] = []
    numbers += f.seen.values
    if let d = f.lost_day { dates.append(d) }
    if let d = f.day { dates.append(d.date) }
    for s in f.sessions {
        numbers += [s.granted_s, s.used_s]
        texts += [s.id, s.place ?? "", s.plan ?? ""]
        dates.append(s.day)
    }
    for p in f.plans {
        guard isTime(p.start) else { return false }
        numbers.append(p.minutes)
        texts += [p.id, p.purpose, p.film ?? ""]
        dates.append(p.date)
    }
    for n in f.notes { texts += [n.id, n.text] }
    for m in f.missing { numbers.append(m.seq); dates.append(m.day) }
    for s in f.sits ?? [] { texts.append(s.id); dates.append(s.day) }
    if let tz = f.tz, TimeZone(identifier: tz) == nil { return false }
    return numbers.allSatisfy { (0...1_000_000_000_000).contains($0) } && texts.allSatisfy { $0.utf16.count <= 1000 }
        && dates.allSatisfy { dayNumber($0) != nil }
}

// MARK: keeping copies

/// The copy a guard keeps of another device's file. A newer one can add minutes but never take any back.
public func accept(copy: DeviceFile?, incoming: DeviceFile?) -> DeviceFile? {
    guard let incoming else { return copy }
    guard let copy else { return incoming }
    if incoming.seq <= copy.seq { return copy }
    let progress: [SessionState] = [.claimed, .cancelled, .open, .ended]
    var fresh = incoming.sessions
    let kept = copy.sessions.map { old -> Session in
        guard let i = fresh.firstIndex(where: { $0.id == old.id }) else { return old }
        var s = fresh.remove(at: i)
        if progress.firstIndex(of: s.state)! < progress.firstIndex(of: old.state)! { s.state = old.state }
        s.day = old.day; s.kind = old.kind; s.used_s = max(s.used_s, old.used_s)
        return s
    }
    var out = incoming
    out.sessions = kept + fresh
    return out
}

/// The other devices' files that should be in Drive but aren't: deleted, changed by hand, or replaced by an old one.
public func missingFiles(device: Device, known: Known, found: [Device: Int], today: String) -> [Missing] {
    Device.allCases.filter { $0 != device }.compactMap { d in
        let seq = ([known[d]?.seq ?? 0] + known.values.map { $0.seen[d] ?? 0 }).max()!
        if found[d] ?? 0 >= seq { return nil }
        let noticed = known.values.flatMap { $0.missing }.filter { $0.device == d && $0.seq >= seq }.map(\.day)
        return Missing(device: d, seq: seq, day: ([today] + noticed).min()!)
    }
}

/// Drops sessions older than a week. The live files stay small.
public func prune(sessions: [Session], today: String) -> [Session] {
    let from = addDays(today, 1 - ExchangeTimes.keepDays)
    return sessions.filter { $0.day >= from }
}

/// The number of the next upload. The device's own clock counts only when nothing else is known at all.
public func nextSeq(last: Int, seen: [Int], google_time: Moment?, device_clock: Moment) -> Int {
    let known = max(last, seen.max() ?? 0)
    let clock = google_time ?? (known > 0 ? nil : device_clock)
    return max(known + 1, clock?.seconds ?? 0)
}

private func join<T>(_ a: [T], _ b: [T], _ id: (T) -> String) -> [T] { a + b.filter { x in !a.contains { id($0) == id(x) } } }

/// The file a device goes on with after a fresh install, or when sync has just been set up. See contract/README.md.
public func restore(device: Device, sync: Bool, drive: Known?, local: DeviceFile?, today: String, now: Moment, guard_version: String) -> DeviceFile {
    var start = local ?? DeviceFile(device: device, written_at: now, guard_version: guard_version)
    guard var own = drive?[device] else {
        let seen = drive?.values.map { $0.seen[device] ?? 0 }.max() ?? 0
        start.seq = max(start.seq, seen)
        start.lost_day = sync && (drive == nil || seen > 0) ? today : nil
        return start
    }
    own.sessions = join(own.sessions, start.sessions, \.id)
    own.plans = join(own.plans, start.plans, \.id)
    own.notes = join(own.notes, start.notes, \.id)
    own.notes_done = join(own.notes_done, start.notes_done, { $0 })
    if let sits = own.sits { own.sits = join(sits, start.sits ?? [], \.id) }
    return own
}

// MARK: notes for later

/// All notes that nobody has ticked off, oldest first.
public func openNotes(known: Known) -> [Note] {
    let done = Set(known.values.flatMap { $0.notes_done })
    return known.values.flatMap { $0.notes }.filter { !done.contains($0.id) }.sorted { ($0.written_at, $0.id) < ($1.written_at, $1.id) }
}

/// A device removes its own notes once they're ticked anywhere, and forgets ticks for notes that are gone.
public func tidyNotes(known: Known, device: Device) -> (notes: [Note], notes_done: [String]) {
    guard let own = known[device] else { return ([], []) }
    let open = Set(openNotes(known: known).map(\.id))
    let others = Set(known.filter { $0.key != device }.values.flatMap { $0.notes }.map(\.id))
    return (own.notes.filter { open.contains($0.id) }, own.notes_done.filter { others.contains($0) })
}

/// Seconds until the next look at Drive. Nil: not at all.
public func nextRead(in_use: Bool, busy: Int) -> Int? { in_use ? ExchangeTimes.beatS << min(busy, 4) : nil }
