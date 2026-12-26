import SwiftUI
import IntentCore

/// One aimless site for 5 minutes, with a reason and a wait.
struct ExceptionView: View {
    @ObservedObject var model: AppModel
    @State private var search = ""
    @State private var place: Status.Choice?
    @State private var reason = ""

    private var matches: [Status.Choice] {
        let all = model.page?.places ?? []
        return Array((search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.id.contains(search.lowercased()) }).prefix(12))
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Exception").font(.system(size: 22, weight: .medium))
                Text("One site from the aimless list for 5 minutes.").font(.system(size: 13)).foregroundColor(Look.soft)
                if let p = place {
                    HStack {
                        Text(p.name).font(.system(size: 16, weight: .medium))
                        Button("Other site") { place = nil }.buttonStyle(Soft(small: true))
                    }
                    Field(prompt: "What for? (at least 15 letters)", text: $reason) { go(p) }
                    Button("Open \(waitText(model.status?.exceptionWait ?? 60))") { go(p) }
                        .buttonStyle(Soft(strong: true)).disabled(reason.count < 15 || model.busy)
                } else {
                    Field(prompt: "Which site?", text: $search) { if matches.count == 1 { place = matches[0] } }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(matches) { p in
                            Button { place = p } label: { Text(p.name).lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(Soft())
                        }
                    }
                }
                MessageLine(model: model)
            }
        }
    }
    private func go(_ p: Status.Choice) { model.exception(place: p.id, reason: reason) }
}

struct EmergencyView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Emergency off").font(.system(size: 22, weight: .medium))
                Text("The Mac is completely normal until 04:00. Then Intent Mode is back by itself, also after a restart. It's noted in your week.")
                    .font(.system(size: 14)).foregroundColor(Look.soft).fixedSize(horizontal: false, vertical: true)
                AdminFields(model: model, button: "Turn off until 04:00", cmd: "off")
                MessageLine(model: model)
            }
        }
    }
}

struct WeekView: View {
    @ObservedObject var model: AppModel
    private static let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE HH:mm"; return f }()

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                Text("This week").font(.system(size: 22, weight: .medium))
                if let w = model.week {
                    bars(w)
                    if w.visits.isEmpty { Text("Nothing yet.").foregroundColor(Look.soft) }
                    ForEach(w.doors) { d in
                        HStack {
                            Text(d.name)
                            Spacer()
                            Text("\(d.visits)× · \(spoken(d.minutes * 60))").monospacedDigit().foregroundColor(Look.soft)
                        }.font(.system(size: 13))
                    }
                    if w.found + w.notYet + w.drifted + w.unanswered > 0 {
                        Text("Something else: \(w.found)× found it, \(w.notYet)× not yet, \(w.drifted)× drifted, \(w.unanswered)× no answer")
                            .font(.system(size: 13)).foregroundColor(Look.soft)
                    }
                    if w.waited_s > 0 { Text("Waited \(spoken(w.waited_s)) altogether").font(.system(size: 13)).foregroundColor(Look.soft) }
                    lines("I need this now", w.urgent)
                    lines("Changes and ways out", w.changes)
                    lines("Every visit", w.visits)
                } else { Text("One moment…").foregroundColor(Look.soft) }
            }
        }
    }

    private func bars(_ w: Week) -> some View {
        let most = max(1, w.days.compactMap(\.minutes).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 14) {
            ForEach(Array(w.days.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 4) {
                    // No data isn't zero.
                    Text(d.minutes.map { spoken($0 * 60) } ?? "no data").font(.system(size: 10)).foregroundColor(Look.soft)
                    RoundedRectangle(cornerRadius: 3).fill(Look.accent).frame(height: d.minutes == nil ? 0 : max(2, CGFloat(d.minutes!) / CGFloat(most) * 70))
                    Text(Self.names[i]).font(.system(size: 11))
                }.frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func lines(_ title: String, _ list: [Week.Line]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 14, weight: .semibold))
                ForEach(list.prefix(40)) { l in
                    HStack(alignment: .top) {
                        Text(Self.clock.string(from: Date(timeIntervalSince1970: Double(l.at.seconds)))).monospacedDigit().foregroundColor(Look.soft).frame(width: 80, alignment: .leading)
                        Text(l.text).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Text(l.detail).monospacedDigit().foregroundColor(Look.soft)
                    }.font(.system(size: 12))
                }
            }
        }
    }
}
