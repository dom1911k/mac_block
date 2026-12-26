import Foundation

public enum Device: String, Codable, CaseIterable, CodingKeyRepresentable { case mac, pc, phone }

public enum Door: String, Codable, CaseIterable {
    case aimless, bass_check, book, chess, claude, exception, japanese, mail, marketplaces
    case mistake, planned, reselling, something_else, urgent
}

/// What an app or site counts as.
public enum SiteCategory: String, Codable, CaseIterable {
    case system, tool, open
    case web, other_browser, filtered, bypass, aimless, streaming, games
    case chess, marketplace, claude, shopping, program, mail, japanese, book, bass_check
}

public enum SessionState: String, Codable { case claimed, cancelled, open, ended }
public enum VisitAnswer: String, Codable { case found, not_yet, drifted }

public struct Session: Codable, Equatable {
    public var id: String
    /// The guard day it began on. It never changes.
    public var day: String
    public var kind: Door
    public var state: SessionState
    public var claimed_at: Moment?
    public var started_at: Moment?
    public var place: String?
    public var plan: String?
    public var granted_s: Int
    public var used_s: Int
    /// The last sign of life while open.
    public var beat_at: Moment
    public var answer: VisitAnswer?

    /// Really opened, not just claimed or cancelled.
    public var wasOpened: Bool { state == .open || state == .ended }

    public init(id: String, day: String, kind: Door, state: SessionState, started_at: Moment? = nil, place: String? = nil,
                granted_s: Int, used_s: Int = 0, beat_at: Moment) {
        self.id = id; self.day = day; self.kind = kind; self.state = state; self.started_at = started_at
        self.place = place; self.granted_s = granted_s; self.used_s = used_s; self.beat_at = beat_at
    }
}

public struct Sit: Codable, Equatable { public var id: String, day: String, counts_at: Moment, evening: Bool }

public struct Plan: Codable, Equatable {
    public var id: String, created_at: Moment, purpose: String, date: String, start: String, minutes: Int, device: Device, film: String?
}

public struct Note: Codable, Equatable, Identifiable {
    public var id: String, written_at: Moment, text: String
    public init(id: String, written_at: Moment, text: String) { self.id = id; self.written_at = written_at; self.text = text }
}

/// Another device's file that should be in Drive but isn't.
public struct Missing: Codable, Equatable { public var device: Device, seq: Int, day: String }

public struct Policy: Codable, Equatable { public var version: Int, rules: [String: Value] }

/// One device's file, in the format of contract/README.md.
public struct DeviceFile: Codable, Equatable {
    public var app = "kekkai-sync"
    public var contract = 1
    public var device: Device
    public var seq: Int
    public var written_at: Moment
    public var guard_version: String
    public var policy_seen: Int
    public var seen: [Device: Int]
    public var sessions: [Session]
    public var plans: [Plan]
    public var notes: [Note]
    public var notes_done: [String]
    public var missing: [Missing]
    public var lost_day: String?
    // Only the phone has these.
    public var tz: String?
    public var day: Day?
    public var sits: [Sit]?
    public var policy: Policy?

    public init(device: Device, written_at: Moment, guard_version: String) {
        self.device = device; seq = 0; self.written_at = written_at; self.guard_version = guard_version
        policy_seen = 0; seen = [:]; sessions = []; plans = []; notes = []; notes_done = []; missing = []
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = try c.decode(String.self, forKey: .app)
        contract = try c.decode(Int.self, forKey: .contract)
        device = try c.decode(Device.self, forKey: .device)
        seq = try c.decode(Int.self, forKey: .seq)
        written_at = try c.decode(Moment.self, forKey: .written_at)
        guard_version = try c.decode(String.self, forKey: .guard_version)
        policy_seen = try c.decode(Int.self, forKey: .policy_seen)
        seen = try c.decodeIfPresent([Device: Int].self, forKey: .seen) ?? [:]
        sessions = try c.decode([Session].self, forKey: .sessions)
        plans = try c.decodeIfPresent([Plan].self, forKey: .plans) ?? []
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        notes_done = try c.decodeIfPresent([String].self, forKey: .notes_done) ?? []
        missing = try c.decodeIfPresent([Missing].self, forKey: .missing) ?? []
        lost_day = try c.decodeIfPresent(String.self, forKey: .lost_day)
        tz = try c.decodeIfPresent(String.self, forKey: .tz)
        day = try c.decodeIfPresent(Day.self, forKey: .day)
        sits = try c.decodeIfPresent([Sit].self, forKey: .sits)
        policy = try c.decodeIfPresent(Policy.self, forKey: .policy)
    }
}

/// A guard's own file and its last good copies of the others.
public typealias Known = [Device: DeviceFile]
