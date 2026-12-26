import Foundation
import Darwin
import OpenDirectory
import IntentCore

/// Carries out what `Gate` decides. Everything runs on `queue`.
/// If this program stops, the firewall and the name setting stay as they are, and launchd starts it again.
final class Daemon {
    private let queue = DispatchQueue(label: "intentmode.daemon")
    private var gate: Gate
    /// What the firewall, the name lookups and the programs follow at the moment.
    private var applied: Access
    private var generation = 0
    private var saved: GateState?
    private var ticks = 0
    private var lastTap = Date()
    private var timer: DispatchSourceTimer?

    private let clock: TrustedClock
    private let box: AccessBox
    private let pf = PFManager()
    private let dns: DNSServer
    private let dnsSettings = DNSSettingsEnforcer()
    private let apps: AppWatcher
    private let filter = CategoryFilter()
    private let updater = Updater()
    private var control: ControlServer!

    private struct Closed { let id: String, name: String, canOpen: Bool, at: Date }
    private var closed: [Closed] = []
    private var update: Updater.Ready?
    private var macUpdate: String?
    private let testEnds: Double? = TestMode.load()?.endsAt
    private var leaving = false

    init() {
        try? FileManager.default.createDirectory(atPath: Paths.versions, withIntermediateDirectories: true)
        let state = StateFile.load()
        clock = TrustedClock(state?.anchor)
        gate = Gate(state, now: clock.now(), tz: systemTimeZone())
        applied = gate.access
        box = AccessBox(applied)
        dns = DNSServer(box: box, pf: pf)
        apps = AppWatcher(applied)
        control = ControlServer { [unowned self] request, uid in self.handle(request, uid: uid) }
    }

    // MARK: starting and stopping

    func start() {
        Log.info("intentmoded \(BuildInfo.version) starting")
        pf.onTableLost = { flushDNSCache() }
        dns.onUnknown = { [weak self] name in self?.queue.async { self?.gate.wasRefused(name) } }
        if !gate.isOff { pf.setup() }
        startDNS()
        // From here on the screen gets answers, also "I need this now".
        do { try control.start() } catch { Log.error("\(error)") }
        DispatchQueue.global().async { [box] in box.set(filter: CategoryFilter.load()) }
        if !gate.isOff {
            dnsSettings.start()
            ChromeSettings.enforce(applied.chromeSettings)
        }
        flushDNSCache()

        apps.onScreenCrashLoop = { [weak self] in self?.queue.async { self?.goBack() } }
        apps.onClosed = { [weak self] id, name, why in self?.queue.async { self?.wasClosed(id, name, why) } }
        apps.start()

        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t

        // intentguard waits for this after an update. Without it the old version comes back.
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            try? FileUtil.writeAtomically(Data(BuildInfo.version.utf8), to: Paths.health)
            self?.updater.prune()
            self?.placeRemover()
        }
    }

    private func startDNS() {
        do { try dns.start() } catch {
            Log.error("\(error). Trying again in 5 s")
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [weak self] in self?.startDNS() }
        }
    }

    func shutdown() {
        queue.sync { save() }
        Log.info("intentmoded stopping")
    }

    /// The line for Recovery Mode always has to find its script.
    private func placeRemover() {
        guard let wanted = FileManager.default.contents(atPath: Paths.current + "/Resources/intentoff") else { return }
        var st = stat()
        let ok = lstat(Paths.remover, &st) == 0 && st.st_uid == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_mode & 0o022 == 0
        if ok && FileManager.default.contents(atPath: Paths.remover) == wanted { return }
        do {
            try FileUtil.writeAtomically(wanted, to: Paths.remover, mode: 0o755)
            run("/usr/sbin/chown", ["root:wheel", Paths.remover])
            Log.info("the remover was put in its place")
        } catch { Log.error("could not write \(Paths.remover): \(error)") }
    }

    // MARK: every second

    private func tick() {
        ticks += 1
        // A tap in the screen also counts as somebody being there.
        let idle = min(systemIdleSeconds() ?? 0, Date().timeIntervalSince(lastTap))
        gate.tick(now: clock.now(), tz: systemTimeZone(), idle: Int(max(0, idle)), playing: displayIsKeptAwake())
        follow()

        if ticks % 60 == 0 { save() }
        if ticks % (clock.synced ? 600 : 60) == 3 { DispatchQueue.global().async { [clock] in clock.syncWithNetwork() } }
        if ticks % 600 == 7 { checkMacUpdates() }
        closed.removeAll { Date().timeIntervalSince($0.at) > 300 }

        if let end = testEnds, Date().timeIntervalSince1970 >= end { leave("the test is over") }
        if gate.uninstallIsDue { leave("uninstalling was asked for") }
        if gate.isOff { return }

        if ticks % 5 == 0 { pf.watchdog() }
        if ticks % 30 == 0 { pf.expire() }
        if ticks % 10 == 0 {
            let settings = applied.chromeSettings
            DispatchQueue.global().async { ChromeSettings.enforce(settings) }
        }
        if ticks % 300 == 0 { placeRemover() }
        if ticks % 5 == 2 { followLockDown() }
        if ticks % 60 == 20, case .open = applied.mode {
            filter.refreshIfDue { [box] in box.set(filter: $0) }
        }
        if ticks % 30 == 10 { lookForUpdate() }
    }

    /// Makes the Mac match what the gate says, and writes down what happened.
    private func follow() {
        if !gate.events.isEmpty {
            HistoryFile.add(gate.events)
            gate.events = []
            save()
        }
        let access = gate.access
        guard access != applied else { return }
        let before = applied
        applied = access

        if access.mode == .off {
            box.set(access, generation: generation)
            apps.set(access)
            pf.remove()
            dnsSettings.stop()
            ChromeSettings.remove()
            Log.warn("Intent Mode is off until 04:00")
            return
        }
        if before.mode == .off {
            pf.setup()
            dnsSettings.start()
            Log.info("Intent Mode is on again")
        }
        // First the firewall, so an answer that is still on its way can't open anything any more.
        if access.closes(before) {
            generation += 1
            pf.reset(generation: generation)
            closed = []
        }
        box.set(access, generation: generation)
        flushDNSCache()
        apps.set(access)
        ChromeSettings.enforce(access.chromeSettings)
    }

    private func save() {
        gate.setAnchor(clock.anchor)
        guard gate.s != saved else { return }
        StateFile.save(gate.s)
        saved = gate.s
    }

    private func followLockDown() {
        if let l = gate.s.lockdown {
            if !SudoRule.exists { Log.warn("the sudo rule is put back"); _ = SudoRule.install(for: l.user) }
        } else if SudoRule.exists { SudoRule.remove() }
    }

    private func wasClosed(_ id: String, _ name: String, _ why: Access.App) {
        closed.removeAll { $0.id == id }
        closed.append(Closed(id: id, name: name, canOpen: why == .unknown, at: Date()))
        if closed.count > 5 { closed.removeFirst() }
    }

    // MARK: requests from the screen

    private static let quiet: Set<String> = ["status", "app_launched", "week", "mypage"]

    func handle(_ r: IPCRequest, uid: uid_t) -> IPCResponse {
        // Slow on purpose (macOS does that), so it's asked before the queue is taken.
        let admin = uid == 0 || (r.user != nil && r.password != nil && Self.isAdmin(r.user!, r.password!))
        return queue.sync {
            if !Self.quiet.contains(r.cmd) { lastTap = Date() }
            var answer = carryOut(r, admin: admin)
            follow()
            if !Self.quiet.contains(r.cmd) {
                save()
                // Which command, never what was typed.
                Log.info("\(r.cmd)\(r.door.map { " \($0)" } ?? ""): \(answer.ok ? "ok" : "refused")")
            }
            answer.status = status()
            return answer
        }
    }

    private func carryOut(_ r: IPCRequest, admin: Bool) -> IPCResponse {
        let id = r.id ?? "", text = r.text ?? ""
        let needsAdmin = IPCResponse.fail("That isn't the name and password of an administrator.")
        func target() -> OwnPage.Target? { OwnPage.Target(rawValue: r.place ?? "") }

        switch r.cmd {
        case "status": return .done()
        case "app_launched":
            if let pid = r.pid { apps.hint(pid: pid) }
            return .done()

        case "open":
            let answer = gate.open(r.door ?? "", text: r.text, place: r.place)
            if answer.ok { closed = [] }
            return answer
        case "open_document": return gate.open("mail", document: true)
        case "confirm": return gate.confirm()
        case "cancel": gate.cancelWaiting(); return .done()
        case "end": return gate.end()
        case "renew": return gate.renew()
        case "answer": gate.answer(r.text); return .done()
        case "note_add": return gate.addNote(text)
        case "note_done": gate.tickNote(id); return .done()

        case "week":
            // What has just happened is in the file already, see `follow`.
            var answer = IPCResponse.done()
            answer.week = Week(history: HistoryFile.text(), today: gate.today, tz: gate.tz)
            return answer
        case "mypage":
            var answer = IPCResponse.done()
            answer.page = gate.page()
            return answer
        case "site_add":
            guard let t = target() else { return .fail("There is no such list.") }
            let known = box.current.filter
            return gate.addSite(text, to: t) { known.matches($0) || DNSServer.blockedUpstream($0) }
        case "site_remove":
            guard let t = target() else { return .fail("There is no such list.") }
            return gate.removeSite(id, from: t)
        case "app_add": return gate.addApp(id, name: text)
        case "app_remove": return gate.removeApp(id)
        case "extension_add": return gate.addExtension(text)
        case "extension_remove": return gate.removeExtension(id)
        case "document_set": return gate.setDocument(text)
        case "mistake":
            let answer = gate.openToday(id, name: closed.first { $0.id == id }?.name ?? id)
            if answer.ok { closed.removeAll { $0.id == id } }
            return answer
        case "closed_seen": closed = []; return .done()

        case "off":
            guard admin else { return needsAdmin }
            gate.turnOff()
            return .done("Off until 04:00.")
        case "on": gate.turnOn(); return .done()
        case "lockdown_on":
            guard admin, let user = r.user else { return needsAdmin }
            guard testEnds == nil else { return .fail("Lock-down needs the real install, not the test.") }
            guard SudoRule.install(for: user) else { return .fail("Lock-down couldn't be switched on for this account.") }
            return gate.lockDown(user: user)
        case "lockdown_off": return gate.endLockDown()
        case "lockdown_keep": gate.keepLockDown(); return .done("Lock-down stays on.")
        case "uninstall":
            guard admin else { return needsAdmin }
            return gate.uninstall()
        case "uninstall_cancel": gate.cancelUninstall(); return .done("Intent Mode stays.")
        case "stop_test":
            guard testEnds != nil else { return .fail("This isn't the test.") }
            leave("the test was stopped")
            return .done("Intent Mode is being removed.")

        case "update_install":
            guard let u = update else { return .fail("There is no update.") }
            do { try updater.activate(u) } catch { return .fail("\(error)") }
            gate.noteUpdate(u.version)
            restartSoon()
            return .done("Version \(u.version) starts in a moment.")
        case "update_file":
            // For building and testing. The file has to be signed like any other update.
            guard admin else { return needsAdmin }
            do { update = try updater.stage(path: text) } catch { return .fail("\(error)") }
            return .done("Version \(update!.version) is ready.")
        default: return .fail("Unknown command.")
        }
    }

    private func status() -> Status {
        var st = gate.status()
        st.testEndsIn = testEnds.map { max(0, Int($0 - Date().timeIntervalSince1970)) }
        st.updateVersion = update?.version
        st.updateText = update?.changelog
        st.closedApps = closed.map { .init(id: $0.id, name: $0.name, canOpen: $0.canOpen) }
        st.macUpdate = macUpdate
        return st
    }

    private static func isAdmin(_ user: String, _ password: String) -> Bool {
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil, !password.isEmpty else { return false }
        do {
            let node = try ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication))
            try node.record(withRecordType: kODRecordTypeUsers, name: user, attributes: nil).verifyPassword(password)
        } catch { return false }
        return run("/usr/sbin/dseditgroup", ["-o", "checkmember", "-m", user, "admin"]).ok
    }

    // MARK: updates

    private func lookForUpdate() {
        guard testEnds == nil, update == nil, applied.mode == .maintenance || applied.mode == .open(.claude, place: nil) else { return }
        updater.look { [weak self] ready in self?.queue.async { self?.update = ready } }
    }

    /// The screen of a new version keeps crashing.
    private func goBack() {
        do {
            let version = try updater.goBack()
            Log.warn("back to version \(version)")
            restartSoon()
        } catch { Log.error("can't go back: \(error)") }
    }

    /// Starts the screen again and stops. intentguard then starts whatever `current` points to.
    private func restartSoon() {
        save()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if let uid = consoleUID() { run("/bin/launchctl", ["kickstart", "-k", "gui/\(uid)/\(Paths.agentLabel)"]) }
            Log.info("stopping for a restart")
            exit(0)
        }
    }

    /// What macOS itself has found out about its updates.
    private func checkMacUpdates() {
        DispatchQueue.global().async {
            let prefs = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.SoftwareUpdate.plist")
            let name = (prefs?["RecommendedUpdates"] as? [[String: Any]])?.first?["Display Name"] as? String
            self.queue.async { self.macUpdate = name }
        }
    }

    // MARK: leaving

    /// Removes everything, with the same script as in Recovery Mode.
    private func leave(_ why: String) {
        guard !leaving else { return }
        leaving = true
        Log.warn("removing Intent Mode: \(why)")
        save()
        SudoRule.remove()
        let script = Paths.current + "/Resources/intentoff"
        if !spawnDetached("/bin/bash", [script, "--now", "--quiet"]) {
            Log.error("could not start \(script)")
            leaving = false
        }
    }
}
