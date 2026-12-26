import AppKit
import Foundation
import IntentCore

/// What the screen shows, and the way to the daemon. The screen decides nothing.
final class AppModel: ObservableObject {
    enum Panel { case none, myPage, week, exception, emergency }

    @Published var status: Status?
    @Published var answering = false
    @Published var busy = false
    @Published var panel = Panel.none { didSet { message = nil; adminPassword = "" } }
    @Published var page: MyPage?
    @Published var week: Week?

    @Published var message: String?
    @Published var isError = false

    @Published var purpose = ""
    @Published var noteText = ""
    @Published var whatText = ""
    @Published var adminUser = NSUserName()
    @Published var adminPassword = ""
    /// The list "refused just now" in the corner.
    @Published var showsMissing = false
    /// Tapped before the daemon was up. Carried out as soon as it is.
    @Published var urgentWanted = false
    /// Until then the menu bar can be reached, to choose a Wi-Fi network.
    @Published var wifiUntil: Date?

    private let queue = DispatchQueue(label: "intentmode.screen")
    private var polling = false
    /// Answers to questions from before the last tap are thrown away.
    private var taps = 0
    private var lastAnswer = Date.distantPast
    private var messageAt = Date()
    private var launched: String?
    private let started = Date()

    /// The daemon is away for a few seconds during an update. That's no reason to close an open visit.
    var state: String { answering || Date().timeIntervalSince(lastAnswer) < 15 ? status?.state ?? "locked" : "locked" }
    /// No answer for over a minute, although the starter tries again every few seconds.
    var isStuck: Bool { Date().timeIntervalSince(max(started, lastAnswer)) > 60 }
    var wifiIsOpen: Bool { (wifiUntil ?? .distantPast) > Date() }

    // MARK: the daemon

    func tick() {
        if message != nil && Date().timeIntervalSince(messageAt) > 12 { message = nil }
        guard !polling else { return }
        polling = true
        let before = taps
        queue.async {
            let answer = try? IPCClient.send(IPCRequest("status"), timeoutSeconds: 5)
            DispatchQueue.main.async {
                self.polling = false
                if before == self.taps { self.take(answer) }
            }
        }
        if showsMissing || panel == .myPage { refreshPage() }
    }

    private func take(_ answer: IPCResponse?) {
        guard let st = answer?.status else {
            answering = false
            return
        }
        status = st
        answering = true
        lastAnswer = Date()
        if urgentWanted {
            urgentWanted = false
            if st.open?.door != "urgent" { urgent() }
        }
        if let open = st.open, let items = open.launch, open.id != launched {
            launched = open.id
            // The full-screen window has to be gone first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { items.forEach(self.launch) }
        }
        if st.open == nil { showsMissing = false }
    }

    func send(_ request: IPCRequest, then: ((IPCResponse) -> Void)? = nil) {
        busy = true
        message = nil
        queue.async {
            let answer: IPCResponse
            do { answer = try IPCClient.send(request, timeoutSeconds: 30) } catch { answer = .fail("\(error)") }
            DispatchQueue.main.async {
                self.taps += 1
                self.busy = false
                self.message = answer.message
                self.isError = !answer.ok
                self.messageAt = Date()
                self.take(answer)
                then?(answer)
            }
        }
    }

    func appStarted(pid: pid_t) {
        queue.async { _ = try? IPCClient.send(IPCRequest("app_launched", pid: pid), timeoutSeconds: 3) }
    }

    // MARK: taps

    func open(_ door: String) { send(IPCRequest("open", door: door)) { if $0.ok { self.panel = .none } } }

    func urgent() {
        panel = .none
        guard answering else { urgentWanted = true; return }
        send(IPCRequest("open", door: "urgent")) { if $0.status == nil { self.urgentWanted = true; self.message = nil } }
    }
    func somethingElse() {
        send(IPCRequest("open", door: "something_else", text: purpose)) { if $0.ok { self.purpose = "" } }
    }
    func exception(place: String, reason: String) {
        send(IPCRequest("open", door: "exception", text: reason, place: place)) { if $0.ok { self.panel = .none } }
    }
    func answer(_ text: String?) { send(IPCRequest("answer", text: text)) { _ in self.whatText = "" } }
    func addNote() {
        guard !noteText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        send(IPCRequest("note_add", text: noteText)) { if $0.ok { self.noteText = "" } }
    }

    func showWeek() {
        panel = .week
        send(IPCRequest("week")) { self.week = $0.week }
    }
    func showMyPage() { panel = .myPage; refreshPage() }
    func showException() { panel = .exception; refreshPage() }
    func toggleMissing() {
        showsMissing.toggle()
        if showsMissing { refreshPage() }
    }
    private func refreshPage() {
        queue.async {
            guard let p = (try? IPCClient.send(IPCRequest("mypage"), timeoutSeconds: 5))?.page else { return }
            DispatchQueue.main.async { self.page = p }
        }
    }
    /// A change on "My page". The page is shown again with it.
    func change(_ request: IPCRequest, then: ((IPCResponse) -> Void)? = nil) {
        send(request) { r in
            self.refreshPage()
            then?(r)
        }
    }
    func withPassword(_ cmd: String, then: ((IPCResponse) -> Void)? = nil) {
        let password = adminPassword
        adminPassword = ""
        send(IPCRequest(cmd, user: adminUser, password: password)) { r in
            if r.ok && cmd == "off" { self.panel = .none }
            self.refreshPage()
            then?(r)
        }
    }

    // MARK: programs

    /// Opens a door's program, or its pages in Chrome when it has no program or that isn't installed.
    private func launch(_ item: Launch) {
        let workspace = NSWorkspace.shared
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        if item.app != SiteLists.chrome, let app = workspace.urlForApplication(withBundleIdentifier: item.app) {
            workspace.openApplication(at: app, configuration: options)
            return
        }
        guard let chrome = workspace.urlForApplication(withBundleIdentifier: SiteLists.chrome) else {
            message = "Google Chrome isn't installed."
            isError = true
            return
        }
        let pages = item.pages.compactMap(URL.init)
        if pages.isEmpty { workspace.openApplication(at: chrome, configuration: options) }
        else { workspace.open(pages, withApplicationAt: chrome, configuration: options) }
    }

    /// The programs on this Mac, for "Add a program".
    static func installedPrograms() -> [Status.Choice] {
        let fm = FileManager.default
        var found: [String: String] = [:]
        for folder in ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            for file in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] {
                var paths = [folder + "/" + file]
                if !file.contains(".") { paths = ((try? fm.contentsOfDirectory(atPath: paths[0])) ?? []).map { paths[0] + "/" + $0 } }
                for p in paths where p.hasSuffix(".app") {
                    if let id = Bundle(path: p)?.bundleIdentifier { found[id] = String((p as NSString).lastPathComponent.dropLast(4)) }
                }
            }
        }
        return found.map { .init(id: $0.key, name: $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
