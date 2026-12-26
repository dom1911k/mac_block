import Foundation

/// "This week", put together from the Mac's own history. Monday to Sunday, days begin at 04:00.
public struct Week: Codable, Equatable {
    public struct Day: Codable, Equatable, Identifiable {
        public var id: String
        /// Nil means no data: Intent Mode wasn't running, or the day is still to come. That isn't zero.
        public var minutes: Int?
    }
    public struct Use: Codable, Equatable, Identifiable { public var id: String, name: String, visits: Int, minutes: Int }
    public struct Line: Codable, Equatable, Identifiable { public var id: Int, at: Moment, text: String, detail: String }

    public var days: [Day] = []
    public var doors: [Use] = []
    public var minutes = 0
    public var waited_s = 0
    public var found = 0, notYet = 0, drifted = 0, unanswered = 0
    /// Uses of "I need this now", each with what it was.
    public var urgent: [Line] = []
    /// Emergency off, lock-down, uninstalling, changes on My page, programs opened for a day.
    public var changes: [Line] = []
    public var visits: [Line] = []

    public init(history: String, today: String, tz: TimeZone) {
        let monday = mondayOf(today)
        let decoder = JSONDecoder()
        // An unreadable line is left out, the rest still counts.
        let all = history.split(separator: "\n").compactMap { try? decoder.decode(Event.self, from: Data($0.utf8)) }
            .filter { let d = dayOf(now: $0.at, tz: tz); return d >= monday && d <= today }
        var seconds: [String: Int] = [:], known = Set<String>(), uses: [String: (visits: Int, seconds: Int)] = [:]
        var ends: [String: Event] = [:], answers: [String: String] = [:]
        for e in all {
            known.insert(dayOf(now: e.at, tz: tz))
            if e.kind == "end", let id = e.id { ends[id] = e }
            if e.kind == "answer", let id = e.id { answers[id] = e.text }
        }
        for (i, e) in all.enumerated() {
            func line(_ text: String, _ detail: String = "") -> Line { Line(id: i, at: e.at, text: text, detail: detail) }
            switch e.kind {
            case "open":
                let door = e.door ?? "", used = e.id.flatMap { ends[$0]?.seconds } ?? 0
                let name = Door(rawValue: door).map(Gate.name) ?? "Maintenance"
                seconds[dayOf(now: e.at, tz: tz), default: 0] += used
                uses[name, default: (0, 0)].visits += 1
                uses[name]!.seconds += used
                waited_s += e.wait ?? 0
                let answer = e.id.flatMap { answers[$0] }
                visits.append(line([name, e.text].compactMap { $0 }.joined(separator: ": "), spoken(used)))
                if door == "urgent" { urgent.append(line(answer ?? "Not said", spoken(used))) }
                if door == "something_else" {
                    switch answer.flatMap(VisitAnswer.init) {
                    case .found: found += 1
                    case .not_yet: notYet += 1
                    case .drifted: drifted += 1
                    case nil: unanswered += 1
                    }
                }
            case "off": changes.append(line("Emergency off"))
            case "on": changes.append(line("On again \(e.text ?? "")"))
            case "lockdown": changes.append(line("Lock-down on"))
            case "unlock": changes.append(line("Lock-down off"))
            case "uninstall": changes.append(line("Uninstalling was asked for"))
            case "page": changes.append(line(e.text ?? ""))
            case "app": changes.append(line("Open for the day: \(e.text ?? "")"))
            case "update": changes.append(line("Update to \(e.text ?? "")"))
            default: break
            }
        }
        days = (0..<7).map { let d = addDays(monday, $0); return Day(id: d, minutes: known.contains(d) ? (seconds[d] ?? 0) / 60 : nil) }
        doors = uses.map { Use(id: $0.key, name: $0.key, visits: $0.value.visits, minutes: $0.value.seconds / 60) }
            .sorted { ($1.minutes, $0.name) < ($0.minutes, $1.name) }
        minutes = seconds.values.reduce(0, +) / 60
        urgent.reverse(); changes.reverse(); visits.reverse()
    }
}
