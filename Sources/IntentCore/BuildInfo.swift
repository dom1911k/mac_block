// The version line is rewritten by scripts/build.sh from the VERSION file.
public enum BuildInfo {
    public static let version = "0.5.0"

    /// The oldest version that understands guard.json and lock-down. Going back never goes below it.
    static let oldestGoodVersion = "0.5.0"
    public static func canGoBack(to v: String) -> Bool {
        VersionCompare.parse(v) != nil && !VersionCompare.isNewer(oldestGoodVersion, than: v)
    }
}

public enum VersionCompare {
    /// Parses "1.2.3" (up to 4 numeric parts). Returns nil for anything else.
    public static func parse(_ s: String) -> [Int]? {
        let parts = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard let n = Int(p), n >= 0 else { return nil }
            out.append(n)
        }
        while out.count < 4 { out.append(0) }
        return out
    }

    /// True if `a` is strictly newer than `b`. Unparseable versions are never newer.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        guard let x = parse(a), let y = parse(b) else { return false }
        for i in 0..<4 where x[i] != y[i] { return x[i] > y[i] }
        return false
    }
}

