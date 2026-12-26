import AppKit
import SwiftUI
import Combine
import IntentCore

/// Borderless full-screen window that can take keyboard focus.
final class KioskWindow: NSWindow {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(frame, display: true)
        isOpaque = true
        backgroundColor = .black
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hasShadow = false
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The small timer, always on top.
final class CornerPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum Mode { case start, locked, open, off }

    let model = AppModel()
    private var mode = Mode.start
    private var windows: [KioskWindow] = []
    private var panel: CornerPanel?
    private var host: NSHostingView<CornerView>?
    /// Where the timer was put last. If it's somewhere else now, it was dragged.
    private var placed: NSRect?
    private var menuItem: NSStatusItem?
    private var timer: Timer?
    private var warned = false
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        buildMenu()

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.model.tick()
            self?.show()
        }
        RunLoop.main.add(timer!, forMode: .common)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.model.tick()
                self?.show(force: true)
            }
        }
        workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.model.appStarted(pid: app.processIdentifier) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            // Later, because this also comes while we switch ourselves: the Dock and the menu bar change the screen too.
            DispatchQueue.main.async {
                guard let self, self.mode == .locked else { return }
                self.buildWindows()
            }
        }
        // At once, not only with the next second.
        model.$status.receive(on: RunLoop.main).sink { [weak self] _ in DispatchQueue.main.async { self?.show() } }.store(in: &cancellables)
        model.tick()
        show(force: true)
    }

    /// ⌘Q does nothing. launchd stops this program when it has to go.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateCancel }

    // MARK: what is on the screen

    private func show(force: Bool = false) {
        switch model.state {
        case "open": showCorner()
        case "off": showOff()
        default: showLocked(force: force)
        }
        let warning = model.status?.open?.warning == true
        if warning && !warned { NSSound(named: "Glass")?.play() }
        warned = warning
    }

    private func leaveMode(for new: Mode) {
        mode = new   // first, because the lines below change the screen and call us again
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        panel?.orderOut(nil)
        panel = nil
        host = nil
        placed = nil
        if let m = menuItem { NSStatusBar.system.removeStatusItem(m) }
        menuItem = nil
        if new != .locked {
            NSApp.presentationOptions = []
            NSApp.setActivationPolicy(.accessory)
            model.wifiUntil = nil
            model.panel = .none
        }
    }

    private func showLocked(force: Bool) {
        if mode != .locked {
            leaveMode(for: .locked)
            NSApp.setActivationPolicy(.regular)
            buildWindows()
        }
        applyKiosk()
        // While a Wi-Fi network is chosen, its password window needs the keyboard.
        if force || !model.wifiIsOpen {
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            if let main = windows.first, !main.isKeyWindow || force { main.makeKeyAndOrderFront(nil) }
        }
        windows.dropFirst().forEach { $0.orderFrontRegardless() }
    }

    /// No Dock, no menu bar, no switching. "Wi-Fi" relaxes that for 2 minutes. AppKit accepts only certain combinations.
    private func applyKiosk() {
        let wifi = model.wifiIsOpen
        let options: NSApplication.PresentationOptions = wifi
            ? [.autoHideDock, .disableProcessSwitching, .disableForceQuit, .disableSessionTermination, .disableHideApplication]
            : [.hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching, .disableForceQuit,
               .disableSessionTermination, .disableHideApplication]
        if NSApp.presentationOptions != options { NSApp.presentationOptions = options }
        let level: NSWindow.Level = wifi ? .normal : .screenSaver
        for w in windows where w.level != level { w.level = level }
    }

    private func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let first = NSScreen.main ?? screens[0]
        for screen in [first] + screens.filter({ $0 != first }) {
            let w = KioskWindow(frame: screen.frame)
            if screen == first { w.contentView = NSHostingView(rootView: LockView(model: model)) } else {
                w.contentView = NSHostingView(rootView: Look.background)
            }
            windows.append(w)
        }
        applyKiosk()
        windows.first?.makeKeyAndOrderFront(nil)
        windows.dropFirst().forEach { $0.orderFrontRegardless() }
    }

    private func showCorner() {
        if mode != .open {
            leaveMode(for: .open)
            let h = NSHostingView(rootView: CornerView(model: model))
            let p = CornerPanel()
            p.contentView = h
            panel = p
            host = h
        }
        guard let p = panel, let h = host else { return }
        // It can be dragged anywhere, and is there again next time.
        if let placed, p.frame.origin != placed.origin, NSEvent.pressedMouseButtons == 0 {
            UserDefaults.standard.set([p.frame.maxX, p.frame.maxY], forKey: "corner")
        }
        if NSEvent.pressedMouseButtons == 0 || placed == nil, let main = NSScreen.main {
            let size = h.fittingSize
            let kept = (UserDefaults.standard.array(forKey: "corner") as? [Double]).map { NSPoint(x: $0[0], y: $0[1]) }
            // Always fully on a screen, also after a monitor was unplugged.
            let area = (NSScreen.screens.first { s in kept.map { s.frame.insetBy(dx: -1, dy: -1).contains($0) } ?? false } ?? main).visibleFrame
            let right = min(max(kept?.x ?? area.maxX - 16, area.minX + size.width), area.maxX)
            let top = min(max(kept?.y ?? area.maxY - 16, area.minY + size.height), area.maxY)
            let frame = NSRect(x: (right - size.width).rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
            if p.frame != frame { p.setFrame(frame, display: true) }
            placed = p.frame
        }
        if !p.isVisible { p.orderFrontRegardless() }
    }

    /// Emergency off: only a small item in the menu bar.
    private func showOff() {
        guard mode != .off else { return }
        leaveMode(for: .off)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Intent Mode: off until \(model.status?.offUntil ?? "04:00")"
        let menu = NSMenu()
        let on = NSMenuItem(title: "Turn it on now", action: #selector(turnOn), keyEquivalent: "")
        on.target = self
        menu.addItem(on)
        item.menu = menu
        menuItem = item
    }
    @objc private func turnOn() { model.send(IPCRequest("on")) }

    // MARK: menu

    /// Never seen, but it makes ⌘C and ⌘V work. There is no "Quit".
    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu(title: "Intent Mode")
        main.addItem(appItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
