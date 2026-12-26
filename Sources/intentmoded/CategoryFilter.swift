import Foundation
import IntentCore

/// The category filter: two public lists, plus a short one that comes with Intent Mode. On behind every door.
/// The public lists are refreshed once a week. Entries are only ever added, so a broken download can't open anything.
final class CategoryFilter {
    private static let sources = [
        (file: "oisd-nsfw.txt", url: "https://nsfw.oisd.nl/domainswild2"),
        (file: "hagezi-nsfw.txt", url: "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/nsfw-onlydomains.txt"),
    ]
    private let q = DispatchQueue(label: "intentmode.filter")
    private var running = false
    private var lastAttempt = Date.distantPast
    private static var stamp: String { Paths.blocklists + "/last-refresh" }
    private static var bundled: String { Paths.current + "/Resources/blocklists/" }

    /// Slow (about a second), so not on the daemon's queue.
    static func load() -> DomainMatcher {
        var m = DomainMatcher()
        for path in sources.map({ path(of: $0.file) }) + [bundled + "extra.txt"] {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                Log.error("filter list missing: \(path)")
                continue
            }
            for e in DomainMatcher.entries(fromListFile: text) { m.add(e) }
        }
        Log.info("category filter loaded: \(m.count) entries")
        return m
    }
    /// The refreshed list, or the one that came with this version.
    private static func path(of file: String) -> String {
        let own = Paths.blocklists + "/" + file
        return FileManager.default.fileExists(atPath: own) ? own : bundled + file
    }

    /// Called every minute while a door is open. Does nothing unless a week has passed.
    func refreshIfDue(done: @escaping (DomainMatcher) -> Void) {
        let last = (try? String(contentsOfFile: Self.stamp, encoding: .utf8)).flatMap(Double.init) ?? 0
        guard !running, Date().timeIntervalSince1970 - last > 7 * 86400, Date().timeIntervalSince(lastAttempt) > 1800 else { return }
        running = true
        lastAttempt = Date()
        q.async {
            let added = Self.sources.compactMap { self.refresh($0.file, $0.url) }
            if !added.isEmpty { try? FileUtil.writeAtomically(Data(String(Date().timeIntervalSince1970).utf8), to: Self.stamp) }
            if added.contains(where: { $0 > 0 }) { done(Self.load()) }
            DispatchQueue.main.async { self.running = false }
        }
    }

    /// The number of new entries, or nil when the list can't be reached through the open door.
    private func refresh(_ file: String, _ url: String) -> Int? {
        guard let data = Download.get(url), let text = String(data: data, encoding: .utf8) else { return nil }
        let fresh = DomainMatcher.entries(fromListFile: text)
        guard fresh.count > 1000 else { return nil }
        var all = Set(DomainMatcher.entries(fromListFile: (try? String(contentsOfFile: Self.path(of: file), encoding: .utf8)) ?? ""))
        let before = all.count
        all.formUnion(fresh)
        guard all.count > before else { return 0 }
        try? FileManager.default.createDirectory(atPath: Paths.blocklists, withIntermediateDirectories: true)
        let out = "# Entries are only added. Source: \(url)\n" + all.sorted().joined(separator: "\n") + "\n"
        guard (try? FileUtil.writeAtomically(Data(out.utf8), to: Paths.blocklists + "/" + file)) != nil else { return nil }
        Log.info("filter list \(file): \(all.count - before) new entries")
        return all.count - before
    }
}

/// Plain downloads. Says nothing about the owner or the Mac.
enum Download {
    static func get(_ url: String, timeout: TimeInterval = 120) -> Data? {
        guard let url = URL(string: url), url.scheme == "https" else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("IntentMode", forHTTPHeaderField: "User-Agent")
        var data: Data?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { d, r, _ in
            if (r as? HTTPURLResponse)?.statusCode == 200 { data = d }
            done.signal()
        }.resume()
        done.wait()
        return data
    }
}
