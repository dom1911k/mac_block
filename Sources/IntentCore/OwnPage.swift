import Foundation

/// "My page": everything personal. It lives only on this Mac.
public struct OwnPage: Codable, Equatable {
    /// Where the owner can add a site.
    public enum Target: String, Codable, CaseIterable, CodingKeyRepresentable {
        case everywhere, claude, mail, japanese, book, reselling, chess, closed

        public var name: String {
            switch self {
            case .everywhere: return "Everywhere"
            case .claude: return "Claude and coding"
            case .mail: return "Mail, Docs and Sheets"
            case .japanese: return "Japanese"
            case .book: return "Get a book"
            case .reselling: return "Reselling"
            case .chess: return "Chess"
            case .closed: return "Closed sites"
            }
        }
        /// What a site on this list counts as.
        var category: SiteCategory? {
            switch self {
            case .everywhere: return nil
            case .claude: return .claude
            case .mail: return .mail
            case .japanese: return .japanese
            case .book: return .book
            case .reselling: return .shopping
            case .chess: return .chess
            case .closed: return .aimless
            }
        }
        /// These sites go on a closed list, which only their door opens. Adding one is stricter, removing one is looser.
        var isClosedList: Bool { category.map(closedCategories.contains) ?? false }
    }
    public struct App: Codable, Equatable, Identifiable {
        public var id: String, name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    public var document: String?
    public var sites: [Target: [String]] = [:]
    public var apps: [App] = []
    /// Chrome extensions, one at a time. The name is only for reading.
    public var extensions: [App] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        document = try? c.decodeIfPresent(String.self, forKey: .document)
        sites = (try? c.decodeIfPresent([Target: [String]].self, forKey: .sites)) ?? [:]
        apps = (try? c.decodeIfPresent([App].self, forKey: .apps)) ?? []
        extensions = (try? c.decodeIfPresent([App].self, forKey: .extensions)) ?? []
    }

    // MARK: reading what was typed or pasted

    /// "https://www.example.com/page?x=1" → "example.com". Nil when it isn't a site.
    public static func site(from text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = t.range(of: "://") { t = String(t[r.upperBound...]) }
        t = String(t.prefix { !"/?#".contains($0) })
        if let at = t.lastIndex(of: "@") { t = String(t[t.index(after: at)...]) }
        if let colon = t.firstIndex(of: ":") { t = String(t[..<colon]) }
        t = DomainMatcher.normalize(t)
        if t.hasPrefix("www.") { t.removeFirst(4) }
        let labels = t.split(separator: ".", omittingEmptySubsequences: false)
        let fine = labels.allSatisfy { l in
            (1...63).contains(l.utf8.count) && l.first != "-" && l.last != "-"
                && l.utf8.allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D }
        }
        guard labels.count >= 2, fine, t.utf8.count <= 253,
              !labels.last!.utf8.allSatisfy({ (0x30...0x39).contains($0) }), !sharedEndings.contains(t) else { return nil }
        return t
    }

    /// Endings that belong to many different sites. Allowing one of them would allow all.
    static let sharedEndings: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "co.jp", "ne.jp", "or.jp", "ac.jp", "go.jp", "com.au", "net.au", "org.au", "co.nz",
        "com.br", "com.cn", "com.hk", "com.tw", "com.sg", "co.kr", "co.in", "co.at", "or.at", "co.za", "com.tr", "com.mx",
        "github.io", "gitlab.io", "pages.dev", "workers.dev", "web.app", "firebaseapp.com", "herokuapp.com", "netlify.app",
        "vercel.app", "cloudfront.net", "amazonaws.com", "azurewebsites.net", "windows.net", "blogspot.com", "wordpress.com",
        "googleusercontent.com", "googleapis.com", "gstatic.com", "akamaized.net", "fastly.net", "b-cdn.net",
    ]

    /// A link from the Chrome Web Store, or the bare ID.
    public static func chromeExtension(from text: String) -> App? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { "/?#".contains($0) }).map(String.init)
        guard let i = parts.lastIndex(where: { $0.utf8.count == 32 && $0.utf8.allSatisfy { (0x61...0x70).contains($0) } }) else { return nil }
        // …/detail/some-extension/<id>
        let slug = i > 0 && parts[i - 1] != "detail" ? parts[i - 1].removingPercentEncoding ?? "" : ""
        let name = slug.replacingOccurrences(of: "-", with: " ")
        return App(id: parts[i], name: name.isEmpty ? parts[i] : name.prefix(1).uppercased() + String(name.dropFirst().prefix(60)))
    }
}
