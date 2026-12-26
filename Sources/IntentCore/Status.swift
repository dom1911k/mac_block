import Foundation

// What the daemon tells the screen. The screen decides nothing, it only shows this.

public struct Launch: Codable, Equatable {
    /// A program, and for Chrome the pages to open in it.
    public var app: String
    public var pages: [String]
    public init(_ app: String, _ pages: [String] = []) { self.app = app; self.pages = pages }
}

public struct Status: Codable {
    public struct DoorButton: Codable, Identifiable {
        public var id: String, name: String, detail: String
    }
    public struct Open: Codable {
        public var id: String, door: String, name: String, purpose: String?
        public var remaining: Int
        /// The last two minutes.
        public var warning: Bool
        /// The countdown stands still, because the Mac isn't being used.
        public var paused: Bool
        /// Set when one tap can go on: the seconds to wait first.
        public var renewWait: Int?
        /// Seconds until the renewed visit begins.
        public var renewsIn: Int?
        /// Set in the last minute before the visit ends because nobody is there.
        public var idleEndsIn: Int?
        /// What to open. Only at the very beginning.
        public var launch: [Launch]?
    }
    public struct Waiting: Codable {
        public var door: String, name: String, text: String?, readyIn: Int
        /// Long waits need a tap at the end.
        public var needsTap: Bool
    }
    public struct Question: Codable, Equatable {
        /// "answer": found it / not yet / drifted. "what": what was it?
        public var kind: String, purpose: String?
    }
    public struct Choice: Codable, Identifiable, Equatable {
        public var id: String, name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }
    public struct ClosedApp: Codable, Identifiable, Equatable {
        public var id: String, name: String, canOpen: Bool
        public init(id: String, name: String, canOpen: Bool) { self.id = id; self.name = name; self.canOpen = canOpen }
    }

    /// "locked", "open" or "off"
    public var state = "locked"
    public var version = BuildInfo.version
    public var doors: [DoorButton] = []
    public var maintenance: DoorButton?
    public var hasDocument = false
    public var open: Open?
    public var waiting: Waiting?
    public var question: Question?
    /// Seconds of the next wait.
    public var elseWait: Int?
    public var urgentWait = 0
    public var exceptionWait: Int?
    public var notes: [Note] = []
    /// One line under the title: closed for the night, or how the day went.
    public var line = ""
    public var notices: [String] = []
    public var lockdown = false
    public var lockdownEndsIn: Int?
    public var uninstallIn: Int?
    /// While off: "04:00".
    public var offUntil: String?

    // Filled in by the daemon.
    public var testEndsIn: Int?
    public var updateVersion: String?
    public var updateText: String?
    public var closedApps: [ClosedApp] = []
    public var macUpdate: String?

    public init() {}
}

public struct MyPage: Codable {
    public struct Entry: Codable, Identifiable {
        public var id: String, name: String
        /// While a change waits: the seconds until it opens.
        public var opensIn: Int?
    }
    public struct SiteGroup: Codable, Identifiable {
        public var id: String, name: String, sites: [Entry]
    }
    public var document: String?
    public var groups: [SiteGroup] = []
    public var apps: [Entry] = []
    public var extensions: [Entry] = []
    public var refused: [String] = []
    /// The door that is open now or was last: refused sites are offered for it.
    public var refusedDoor: String?
    public var refusedDoorName: String?
    public var places: [Status.Choice] = []
    /// Looser rules of an update that still wait: how many, and the seconds until the next one applies.
    public var updateRules = 0
    public var updateRulesIn: Int?
    public init() {}
}
