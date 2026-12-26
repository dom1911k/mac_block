import Foundation

/// A setting's value, as in contract/rules.json.
public enum Value: Codable, Equatable {
    case number(Int), text(String), flag(Bool), numbers([Int]), texts([String])
    /// Anything else someone may have written into a file. Never valid.
    case other

    public init(from decoder: Decoder) throws {
        guard let c = try? decoder.singleValueContainer() else { self = .other; return }
        if let v = try? c.decode(Bool.self) { self = .flag(v) }
        else if let v = try? c.decode(Int.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) }
        else if let v = try? c.decode([String].self) { self = .texts(v) }
        else if let v = try? c.decode([Int].self) { self = .numbers(v) }
        else { self = .other }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let v): try c.encode(v)
        case .text(let v): try c.encode(v)
        case .flag(let v): try c.encode(v)
        case .numbers(let v): try c.encode(v)
        case .texts(let v): try c.encode(v)
        case .other: try c.encodeNil()
        }
    }
}

/// Every setting. A test checks that these are exactly the ones in contract/rules.json.
public enum RuleName: String, Codable, CaseIterable, CodingKeyRepresentable {
    case aimless_min, share_min, marketplaces_min, chess_min, claude_min, last_start, sit_min
    case visit_phone_min, visit_computer_min, loosening_h
    case evening_from, visit_waits_s, offline_visit_wait_s, purpose_words, reason_chars
    case exception_min, exception_waits_s, exception_late_from, exception_least_wait_s
    case urgent_phone_min, urgent_computer_min, urgent_waits_s, payment_page_min
    case computers_close, computers_open, reselling_weekday, reselling_from, reselling_to
    case japanese_visit_min, claude_visit_min, mail_visit_min, book_visit_min, book_per_day
    case bass_check_visit_min, bass_check_per_day
    case plan_ahead_h, plan_least_min, plan_most_min, film_most_min, plan_slip_min, plans_per_day, plans_per_week
    case guarding
    case closed, door_places, tools, tab_places, door_devices, side_doors, door_opens
}

public struct RuleRow: Decodable {
    public enum Looser: String, Decodable { case more, less, any, added, removed }
    public var value: Value
    public var looser: Looser
    public var limit: Value?
    public var shared: Bool?
    var isList: Bool { looser == .added || looser == .removed }
}

public enum RuleTable {
    private struct Table: Decodable { var rules: [RuleName: RuleRow] }
    /// The numbers of the contract. They are part of the program, so they can't be missing.
    // swiftlint:disable:next force_try
    public static let rows: [RuleName: RuleRow] = try! JSONDecoder().decode(Table.self, from: Data(contractRulesJSON.utf8)).rules
}

/// One complete set of settings.
public struct Rules: Codable, Equatable {
    public private(set) var values: [RuleName: Value]

    public static let defaults = Rules(RuleTable.rows.mapValues { $0.value })

    /// Missing or unusable settings take the contract's value.
    public init(_ v: [RuleName: Value]) {
        values = RuleTable.rows.mapValues { $0.value }
        for (name, value) in v where Rules.sameKind(value, RuleTable.rows[name]!.value) { values[name] = value }
    }
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Value].self)
        self.init(Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in RuleName(rawValue: k).map { ($0, v) } }))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }

    static func sameKind(_ a: Value, _ b: Value) -> Bool {
        switch (a, b) {
        case (.number, .number), (.text, .text), (.flag, .flag), (.numbers, .numbers), (.texts, .texts): return true
        default: return false
        }
    }

    public subscript(_ name: RuleName) -> Value {
        get { values[name]! }
        set { if Rules.sameKind(newValue, values[name]!) { values[name] = newValue } }
    }
    public func int(_ n: RuleName) -> Int { if case .number(let v) = self[n] { return v }; return 0 }
    public func time(_ n: RuleName) -> String { if case .text(let v) = self[n] { return v }; return "04:00" }
    public func steps(_ n: RuleName) -> [Int] { if case .numbers(let v) = self[n] { return v }; return [0] }
    public func list(_ n: RuleName) -> [String] { if case .texts(let v) = self[n] { return v }; return [] }
}

/// A change that waits. For lists, `value` is the one entry that is added or removed.
public struct Pending: Codable, Equatable {
    public var field: RuleName
    public var value: Value
    public var since: Moment
}

public struct Logged: Codable, Equatable {
    public enum Why: String, Codable { case unknown, not_shared, bad_value, hard_limit }
    public var field: String
    public var why: Why
}

/// The step list for the nth use: the last step repeats.
public func step(_ steps: [Int], _ n: Int) -> Int { steps.isEmpty ? 0 : steps[min(n, steps.count - 1)] }

func isTime(_ s: String) -> Bool {
    s.range(of: #"^([01][0-9]|2[0-3]):[0-5][0-9]$"#, options: .regularExpression) != nil
}

private func valid(_ row: RuleRow, _ value: Value) -> Bool {
    switch (row.value, value) {
    case (.texts, .texts): return true
    case (.number, .number(let n)): return n >= 0
    case (.text, .text(let t)): return isTime(t)
    default: return false
    }
}

private func size(_ v: Value) -> Int {
    switch v {
    case .number(let n): return n
    case .text(let t): return guardSeconds(t)
    case .flag(let b): return b ? 1 : 0
    default: return 0
    }
}

private func isLooser(_ row: RuleRow, from: Value, to: Value) -> Bool {
    if row.looser == .any { return true }
    if case .numbers(let a) = from, case .numbers(let b) = to {
        return (0..<max(a.count, b.count)).contains { step(b, $0) < step(a, $0) }
    }
    return row.looser == .more ? size(to) > size(from) : size(to) < size(from)
}

/// What the phone's policy asks for, on top of this version's own numbers. Hard limits always win.
public func wantedRules(policy: Policy?) -> (wanted: Rules, log: [Logged]) {
    var wanted = Rules.defaults
    var log: [Logged] = []
    for (field, value) in (policy?.rules ?? [:]).sorted(by: { $0.key < $1.key }) {
        guard let name = RuleName(rawValue: field), let row = RuleTable.rows[name] else { log.append(.init(field: field, why: .unknown)); continue }
        if row.shared != true { log.append(.init(field: field, why: .not_shared)) }
        else if !valid(row, value) { log.append(.init(field: field, why: .bad_value)) }
        else if let limit = row.limit, value != limit, isLooser(row, from: limit, to: value) {
            wanted[name] = limit
            log.append(.init(field: field, why: .hard_limit))
        } else { wanted[name] = value }
    }
    return (wanted, log)
}

/// Stricter at once, looser after 24 hours, counted from when this guard first saw it. A wish that
/// changes starts a new wait, one that's taken back is dropped. Without `active` this version's own
/// numbers are the starting point, so a reinstall doesn't skip the wait.
/// `waits` is false only where the owner accepted it: on the Mac while lock-down is off.
public func applyRules(active: Rules?, pending: [Pending], wanted: Rules, waits: Bool, now: Moment) -> (active: Rules, pending: [Pending]) {
    var next = active ?? .defaults
    let delay = next.int(.loosening_h) * 3600
    var waiting: [Pending] = []

    /// True when a looser change may apply now. Otherwise it goes on waiting.
    func due(_ field: RuleName, _ value: Value) -> Bool {
        if !waits { return true }
        let since = pending.first { $0.field == field && $0.value == value }?.since ?? now
        if now - since >= delay { return true }
        waiting.append(Pending(field: field, value: value, since: since))
        return false
    }

    for name in RuleName.allCases {
        let row = RuleTable.rows[name]!
        if row.isList {
            let have = next.list(name), want = wanted.list(name)
            let haveSet = Set(have), wantSet = Set(want)
            let added = want.filter { !haveSet.contains($0) }.filter { row.looser == .removed || due(name, .text($0)) }
            let removed = Set(have.filter { !wantSet.contains($0) }.filter { row.looser == .added || due(name, .text($0)) })
            next[name] = .texts((have.filter { !removed.contains($0) } + added).sorted())
        } else if next[name] != wanted[name] {
            if !isLooser(row, from: next[name], to: wanted[name]) || due(name, wanted[name]) { next[name] = wanted[name] }
        }
    }
    return (next, waiting)
}
