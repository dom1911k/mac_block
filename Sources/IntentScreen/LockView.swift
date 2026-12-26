import SwiftUI
import IntentCore

/// The full screen while no door is open.
struct LockView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            Look.background.ignoresSafeArea()
            VStack(spacing: 0) {
                GeometryReader { space in
                    ScrollView(showsIndicators: false) {
                        content.frame(maxWidth: 760).padding(.horizontal, 40).padding(.vertical, 24)
                            .frame(maxWidth: .infinity, minHeight: space.size.height)
                    }
                }
                BottomBar(model: model).frame(maxWidth: 760).padding(.horizontal, 40).padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.panel {
        case .myPage: MyPageView(model: model)
        case .week: WeekView(model: model)
        case .exception: ExceptionView(model: model)
        case .emergency: EmergencyView(model: model)
        case .none: home
        }
    }

    private var home: some View {
        VStack(spacing: 16) {
            Text("What are you here for?").font(.system(size: 34, weight: .semibold)).foregroundColor(.white)
            if let line = model.status?.line, !line.isEmpty { Text(line).font(.system(size: 14)).foregroundColor(Look.soft) }
            TestBanner(model: model)
            if !model.answering { StartingView(model: model) }
            MessageLine(model: model, size: 14)
            if let st = model.status, model.answering {
                if let q = st.question { QuestionView(model: model, question: q) }
                if let w = st.waiting { WaitingView(model: model, waiting: w) } else {
                    Doors(model: model, status: st)
                    if let wait = st.elseWait { ElseLine(model: model, wait: wait) }
                }
                ClosedApps(model: model, apps: st.closedApps)
                NotesView(model: model, notes: st.notes)
            }
        }
    }
}

struct Doors: View {
    @ObservedObject var model: AppModel
    let status: Status

    var body: some View {
        if !status.doors.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(status.doors) { d in
                    HStack(spacing: 8) {
                        big(d.name, d.detail, Look.icon(d.id)) { model.open(d.id) }
                        if d.id == "mail" && status.hasDocument {
                            Button { model.send(IPCRequest("open_document")) } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: "doc.text").font(.system(size: 18))
                                    Text("Document").font(.system(size: 11))
                                }
                                .foregroundColor(.white).frame(width: 78, height: 72)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Look.card))
                            }
                            .buttonStyle(.plain).help("Opens your own document directly")
                        }
                    }
                }
            }
            .disabled(model.busy)
        }
    }

    private func big(_ name: String, _ detail: String, _ icon: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 20)).foregroundColor(Look.accent).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 18, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(detail).font(.system(size: 12)).foregroundColor(Look.soft).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 72)
            .background(RoundedRectangle(cornerRadius: 12).fill(Look.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ElseLine: View {
    @ObservedObject var model: AppModel
    let wait: Int
    var body: some View {
        HStack {
            Field(prompt: "Something else: what are you looking for? (3 words)", text: $model.purpose) { model.somethingElse() }
            Button("Open \(waitText(wait))") { model.somethingElse() }
                .buttonStyle(Soft(strong: true)).disabled(model.purpose.isEmpty || model.busy)
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Look.card))
    }
}

struct WaitingView: View {
    @ObservedObject var model: AppModel
    let waiting: Status.Waiting
    var body: some View {
        Card {
            VStack(spacing: 12) {
                Text(waiting.readyIn > 0 ? "\(waiting.name) opens in \(countdown(waiting.readyIn))" : "\(waiting.name) is ready")
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                if let t = waiting.text, !t.isEmpty { Text("“\(t)”").font(.system(size: 15)).foregroundColor(Look.soft).multilineTextAlignment(.center) }
                HStack {
                    if waiting.needsTap && waiting.readyIn == 0 {
                        Button("Open now") { model.send(IPCRequest("confirm")) }.buttonStyle(Soft(strong: true)).keyboardShortcut(.defaultAction)
                    }
                    Button("Not needed any more") { model.send(IPCRequest("cancel")) }.buttonStyle(Soft()).keyboardShortcut(.cancelAction)
                }
                if waiting.needsTap && waiting.readyIn > 0 {
                    Text("You can walk away. It waits 5 minutes for your tap.").font(.system(size: 12)).foregroundColor(Look.soft)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// After "Something else" and "I need this now". Any answer is fine, also none.
struct QuestionView: View {
    @ObservedObject var model: AppModel
    let question: Status.Question
    var body: some View {
        Card {
            HStack(spacing: 10) {
                if question.kind == "answer" {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How did it go?").font(.system(size: 14, weight: .medium))
                        if let p = question.purpose { Text(p).font(.system(size: 12)).foregroundColor(Look.soft).lineLimit(1) }
                    }
                    Spacer()
                    Button("Found it") { model.answer("found") }.buttonStyle(Soft())
                    Button("Not yet") { model.answer("not_yet") }.buttonStyle(Soft())
                    Button("Drifted") { model.answer("drifted") }.buttonStyle(Soft())
                } else {
                    Text("What was it?").font(.system(size: 14, weight: .medium))
                    Field(prompt: "A few words, for your weekly review", text: $model.whatText) { model.answer(model.whatText) }
                    Button("Save") { model.answer(model.whatText) }.buttonStyle(Soft()).disabled(model.whatText.isEmpty)
                }
                Button("Skip") { model.answer(nil) }.buttonStyle(.plain).font(.system(size: 12)).foregroundColor(Look.soft)
            }
        }
    }
}

/// A program was just closed. If that was wrong, one tap opens it for today or for good.
struct ClosedApps: View {
    @ObservedObject var model: AppModel
    let apps: [Status.ClosedApp]
    var small = false
    var body: some View {
        ForEach(apps) { a in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(a.canOpen ? "\(a.name) isn't on your lists." : "\(a.name) can't open now.").font(.system(size: small ? 11 : 13))
                    Spacer(minLength: 4)
                    if !small { buttons(a) }
                }
                if small { HStack { buttons(a) } }
            }
            .foregroundColor(.white)
            .padding(small ? 8 : 12).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
        }
    }
    @ViewBuilder private func buttons(_ a: Status.ClosedApp) -> some View {
        if a.canOpen {
            Button("Open today") { model.send(IPCRequest("mistake", id: a.id)) { if $0.ok { Self.start(a.id) } } }.buttonStyle(Soft(strong: true, small: small))
            Button("Always allow") { model.send(IPCRequest("app_add", text: a.name, id: a.id)) }.buttonStyle(Soft(small: small))
        }
        Button("OK") { model.send(IPCRequest("closed_seen")) }.buttonStyle(Soft(small: small))
    }
    private static func start(_ id: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

/// A thought for later, instead of a visit now.
struct NotesView: View {
    @ObservedObject var model: AppModel
    let notes: [Note]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Field(prompt: "A note for later", text: $model.noteText) { model.addNote() }
                if !model.noteText.isEmpty { Button("Keep") { model.addNote() }.buttonStyle(Soft()) }
            }
            ForEach(notes) { n in
                HStack(alignment: .top) {
                    Button { model.send(IPCRequest("note_done", id: n.id)) } label: { Image(systemName: "circle") }
                        .buttonStyle(.plain).foregroundColor(Look.soft).help("Done").accessibilityLabel("Done: \(n.text)")
                    Text(n.text).font(.system(size: 13)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            }
        }
        .padding(.top, 4)
    }
}

struct StartingView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 6) {
            Text("Intent Mode is starting…").font(.system(size: 14)).foregroundColor(Look.soft)
            if Date().timeIntervalSince(model.started) > 60 {
                Text("This takes too long. Hold the power button to restart the Mac. If that doesn't help, start Recovery Mode, open Terminal and type:\nsh /Volumes/*/Users/Shared/intentoff")
                    .font(.system(size: 13)).foregroundColor(.white).multilineTextAlignment(.center)
            }
        }
    }
}

struct TestBanner: View {
    @ObservedObject var model: AppModel
    var small = false
    var body: some View {
        if let left = model.status?.testEndsIn {
            HStack {
                Text(small ? "Test: \(countdown(left))" : "This is the test. Everything is removed in \(countdown(left)), or when you restart the Mac.")
                    .font(.system(size: small ? 11 : 13, weight: .medium))
                Spacer(minLength: 4)
                Button("Stop the test") { model.send(IPCRequest("stop_test")) }.buttonStyle(.plain)
                    .font(.system(size: small ? 11 : 13, weight: .semibold)).underline().disabled(model.busy)
            }
            .foregroundColor(.black)
            .padding(.horizontal, 12).padding(.vertical, small ? 5 : 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 1, green: 0.84, blue: 0.35)))
        }
    }
}

/// Always in view: "I need this now", and the small things.
struct BottomBar: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 14) {
            Button { model.urgent() } label: {
                HStack {
                    Text("I need this now").font(.system(size: 17, weight: .semibold))
                    Text(model.urgentWanted ? "Opens in a moment…" : "20 min, \(waitText(model.status?.urgentWait ?? 0))").font(.system(size: 13)).opacity(0.85)
                }
                .foregroundColor(.white).frame(maxWidth: .infinity).padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 12).fill(Look.urgent))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                if model.panel != .none { Button("Back") { model.panel = .none }.buttonStyle(Soft(strong: true)).keyboardShortcut(.cancelAction) }
                if let m = model.status?.maintenance {
                    Button("Maintenance · \(m.detail)") { model.open("maintenance") }.buttonStyle(Soft()).help("System Settings, App Store and updates")
                }
                if model.status?.exceptionWait != nil { Button("Exception") { model.showException() }.buttonStyle(Soft()) }
                Button("My page") { model.showMyPage() }.buttonStyle(Soft())
                Button("This week") { model.showWeek() }.buttonStyle(Soft())
                if model.wifiIsOpen {
                    Button("Wi-Fi: done") { model.wifiUntil = nil }.buttonStyle(Soft(strong: true))
                } else {
                    Button("Wi-Fi") { model.wifiUntil = Date().addingTimeInterval(120) }.buttonStyle(Soft()).help("Shows the menu bar for 2 minutes")
                }
                Spacer(minLength: 0)
                Button("Emergency off") { model.panel = .emergency }.buttonStyle(Soft())
            }
            if let v = model.status?.updateVersion {
                HStack {
                    Text("Update available: \(v)").font(.system(size: 12, weight: .medium))
                    if let t = model.status?.updateText { Text(t).font(.system(size: 12)).foregroundColor(Look.soft).lineLimit(1) }
                    Spacer()
                    Button("Install") { model.send(IPCRequest("update_install")) }.buttonStyle(Soft(strong: true, small: true)).disabled(model.busy)
                }.foregroundColor(.white)
            }
            HStack {
                if let m = model.status?.macUpdate { Text("\(m) is ready. Open Maintenance to install it.") }
                Spacer()
                if model.status?.lockdown == true { Text("Lock-down is on") }
                Text("Intent Mode \(BuildInfo.version)")
            }
            .font(.system(size: 11)).foregroundColor(.white.opacity(0.4))
        }
    }
}
