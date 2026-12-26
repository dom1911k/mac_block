import Foundation

/// What is open right now. The daemon asks it about every name lookup and every program.
public struct Access: Equatable {
    public enum Mode: Equatable {
        case locked
        case maintenance
        case open(Door, place: String?)
        /// Emergency off: Intent Mode does nothing.
        case off
    }
    public var mode: Mode
    public var rules: Rules
    /// Programs opened for today with "This is a mistake".
    public var today: Set<String> = []

    public init(mode: Mode, rules: Rules, today: Set<String> = []) { self.mode = mode; self.rules = rules; self.today = today }

    /// Whether something that was open before is closed now. Only then connections have to be cut.
    public func closes(_ before: Access) -> Bool {
        if mode != before.mode { return before.mode != .locked }
        func lost(_ list: RuleName, from a: Access, in b: Access) -> Bool { !Set(a.rules.list(list)).isSubset(of: b.rules.list(list)) }
        return lost(.closed, from: self, in: before) || lost(.door_places, from: before, in: self) || lost(.tools, from: before, in: self)
    }

    public enum Site: Equatable {
        case allowed
        /// Caught by the category filter. Never shown anywhere.
        case filtered
        /// On a list, and this door doesn't open that list.
        case closed(SiteCategory)
        /// On no list. Can be added on "My page".
        case unknown
    }

    public func site(_ raw: String, filter: (String) -> Bool) -> Site {
        if mode == .off { return .allowed }
        let name = DomainMatcher.normalize(raw)
        let category = sortSite(site: name, rules: rules)
        if category == .bypass { return .closed(.bypass) }
        if filter(name) { return .filtered }
        if SiteLists.always.matches(name) { return .allowed }
        // The closed lists come first, so nothing on them can be opened "everywhere".
        if category == .web && isEverywhere(name) { return .allowed }
        let answer: Site = category == .web ? .unknown : .closed(category)
        switch mode {
        case .off: return .allowed
        case .locked: return answer
        case .maintenance: return SiteLists.maintenance.matches(name) ? .allowed : answer
        case .open(let door, let place):
            if SiteLists.helpers(door).matches(name) { return .allowed }
            let id = SiteLists.placeID(name, rules: rules)
            return mayStay(door: door, chosen: place, place: id, category: category, rules: rules) ? .allowed : answer
        }
    }

    private func isEverywhere(_ name: String) -> Bool {
        rules.list(.tools).contains { t in
            guard t.hasPrefix("site:") else { return false }
            let site = t.dropFirst(5)
            return name == site || name.hasSuffix("." + site)
        }
    }

    public enum App: Equatable {
        case allowed
        /// Allowed only as long as this door is open. Running programs may stay without internet, so no work gets lost.
        case whileOpen
        case closed(SiteCategory)
        /// On no list: "Open today" and "Always allow" are offered.
        case unknown
        /// System Settings and the App Store.
        case maintenance
        case chromeWithoutDoor
    }

    /// `system` means it's part of macOS. `window` is false for small programs without a Dock icon.
    public func app(_ id: String, system: Bool, window: Bool) -> App {
        if mode == .off { return .allowed }
        let category = sortProgram(app: id, system: false, rules: rules)
        var door: Door?, place: String?
        if case .open(let d, let p) = mode { door = d; place = p }

        if closedCategories.contains(category) {
            guard let door, mayStay(door: door, chosen: place, place: SiteLists.placeID(id, rules: rules), category: category, rules: rules)
            else { return .closed(category) }
            return .allowed
        }
        if id == SiteLists.chrome { return door == nil ? .chromeWithoutDoor : .allowed }
        if SiteLists.maintenanceApps.contains(id) { return mode == .maintenance || door == .urgent ? .allowed : .maintenance }
        // Programs of a door, such as Claude, may run all the time. Without their door they have no internet.
        if system || category != .program || !window || today.contains(id) { return .allowed }
        return door == .urgent ? .whileOpen : .unknown
    }

    /// Chrome's settings, written by the daemon. Only the extensions on "My page" can be installed.
    public var chromeSettings: [String: Any] {
        let allowed = rules.list(.tools).filter { $0.hasPrefix("extension:") }.map { String($0.dropFirst(10)) }
        return [
            "DnsOverHttpsMode": "off",              // names are looked up by Intent Mode only
            "ProxyMode": "direct",
            "IncognitoModeAvailability": 1,         // no private windows
            "BrowserGuestModeEnabled": false,
            "SafeSitesFilterBehavior": 1,
            "ForceGoogleSafeSearch": true,
            "ForceYouTubeRestrict": 2,
            "ExtensionInstallBlocklist": ["*"],
            "ExtensionInstallAllowlist": allowed,
            "URLBlocklist": ["chrome://flags", "chrome://net-internals", "chrome://net-export"],
        ]
    }
}

/// Names that were refused while a door was open, for "What was refused just now". Only in memory.
public struct Refused {
    private var seen: [String: Moment] = [:]
    public init() {}

    /// Advertising and counting. Refusing these breaks nothing, so they would only clutter the list.
    private static let noise = DomainMatcher(entries: [
        "google-analytics.com", "googletagmanager.com", "googletagservices.com", "doubleclick.net", "googlesyndication.com",
        "googleadservices.com", "adservice.google.com", "adtrafficquality.google", "facebook.net", "hotjar.com", "segment.io",
        "segment.com", "sentry.io", "datadoghq.com", "datadoghq-browser-agent.com", "newrelic.com", "nr-data.net", "amplitude.com",
        "mixpanel.com", "intercom.io", "intercomcdn.com", "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "adnxs.com",
        "amazon-adsystem.com", "scorecardresearch.com", "statsigapi.net", "bing.com", "clarity.ms", "optimizely.com",
        "gvt1.com", "gvt2.com", "beacons.gcp.gvt2.com", "update.googleapis.com", "safebrowsing.googleapis.com",
        "optimizationguide-pa.googleapis.com", "content-autofill.googleapis.com", "clients2.google.com", "clients4.google.com",
        "android.clients.google.com", "mtalk.google.com", "arpa", "local",
    ])
    /// Sites with many different things under one name: there the full name is shown.
    private static let split = ["google.com", "apple.com", "microsoft.com", "amazon.com"]

    public mutating func add(_ raw: String, now: Moment) {
        let name = DomainMatcher.normalize(raw)
        guard name.contains("."), !Self.noise.matches(name), let site = Self.siteOf(name) else { return }
        seen[site] = now
        if seen.count > 200, let oldest = seen.min(by: { $0.value < $1.value }) { seen[oldest.key] = nil }
    }

    /// "cdn.shop.example.co.uk" → "example.co.uk"
    static func siteOf(_ name: String) -> String? {
        let labels = name.split(separator: ".")
        for n in 2...max(2, labels.count) where n <= labels.count {
            let end = labels.suffix(n).joined(separator: ".")
            if split.contains(end) { return OwnPage.site(from: name) }
            if let site = OwnPage.site(from: end) { return site }
        }
        return nil
    }

    /// The last 10 minutes, newest first.
    public mutating func list(now: Moment) -> [String] {
        seen = seen.filter { now - $0.value < 600 && $0.value - now < 600 }
        return seen.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }
    public mutating func forget(_ site: String) { seen[site] = nil }
}
