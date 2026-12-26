#if INTENTMODE_CI
import AppKit
import SwiftUI
import IntentCore

/// Pictures of every screen with made-up contents, to look at after a build on GitHub. Not in releases.
enum Pictures {
    static func make(in folder: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

        func model(_ change: (AppModel, inout Gate) -> Void) -> AppModel {
            // 6 January 2031, a Monday, at 10:00 in Berlin.
            let tz = TimeZone(identifier: "Europe/Berlin")!
            var gate = Gate(nil, now: localTime(date: "2031-01-06", time: "10:00", tz: tz), tz: tz)
            let m = AppModel()
            change(m, &gate)
            m.status = gate.status()
            m.page = gate.page()
            m.answering = true
            return m
        }
        func pass(_ gate: inout Gate, _ seconds: Int) {
            var now = gate.now
            for _ in 0..<seconds { now = now + 1; gate.tick(now: now, tz: gate.tz, idle: 0, playing: false) }
        }
        func none(_ s: String) -> Bool { false }
        func save<V: View>(_ name: String, _ view: V, width: CGFloat, height: CGFloat?) {
            let host = NSHostingView(rootView: view)
            host.appearance = NSAppearance(named: .darkAqua)
            host.frame = NSRect(x: 0, y: 0, width: width, height: height ?? host.fittingSize.height)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name).png"))
        }

        save("1-locked", LockView(model: model { _, g in _ = g.setDocument("https://docs.google.com/document/d/example"); _ = g.addNote("Opening hours of the museum") }), width: 1280, height: 800)
        save("2-waiting", LockView(model: model { _, g in _ = g.open("something_else", text: "opening hours museum") }), width: 1280, height: 800)
        save("3-question", LockView(model: model { _, g in
            _ = g.open("something_else", text: "opening hours museum"); pass(&g, 60); _ = g.end()
        }), width: 1280, height: 800)
        save("4-night", LockView(model: model { _, g in pass(&g, 13 * 3600 + 60) }), width: 1280, height: 800)
        save("5-starting", { let m = AppModel(); return LockView(model: m) }(), width: 1280, height: 800)
        save("6-my-page", LockView(model: model { m, g in
            _ = g.addSite("shop.example", to: .everywhere, filter: none)
            _ = g.addSite("books.example", to: .book, filter: none)
            _ = g.addApp("com.example.editor", name: "Editor")
            _ = g.addExtension("https://chromewebstore.google.com/detail/example-extension/abcdefghijklmnopabcdefghijklmnop")
            _ = g.open("mail"); g.wasRefused("cdn.example.org"); _ = g.end()
            m.panel = .myPage
        }), width: 1280, height: 2000)
        save("7-week", LockView(model: model { m, g in
            _ = g.open("mail"); pass(&g, 1500); _ = g.end()
            _ = g.open("something_else", text: "opening hours museum"); pass(&g, 600); _ = g.end(); g.answer("found")
            _ = g.open("urgent"); pass(&g, 300); _ = g.end(); g.answer("train was cancelled")
            let lines = g.events.compactMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
            m.week = Week(history: lines.joined(separator: "\n"), today: g.today, tz: g.tz)
            m.panel = .week
        }), width: 1280, height: 900)
        save("8-exception", LockView(model: model { m, _ in m.panel = .exception }), width: 1280, height: 800)
        save("9-emergency", LockView(model: model { m, _ in m.panel = .emergency }), width: 1280, height: 800)
        save("a-corner", CornerView(model: model { _, g in _ = g.open("claude"); pass(&g, 120) }), width: 300, height: nil)
        save("b-corner-end", CornerView(model: model { _, g in _ = g.open("mail"); pass(&g, 1700) }), width: 300, height: nil)
        save("c-corner-missing", CornerView(model: model { m, g in _ = g.open("japanese"); g.wasRefused("cdn.example.org"); m.showsMissing = true }), width: 300, height: nil)
        print("pictures are in \(folder)")
        exit(0)
    }
}
#endif
