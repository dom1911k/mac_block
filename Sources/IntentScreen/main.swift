import AppKit

// IntentScreen: what you see. Started at login by launchd, and again whenever it stops.

#if INTENTMODE_CI
if let i = CommandLine.arguments.firstIndex(of: "--pictures") { Pictures.make(in: CommandLine.arguments[i + 1]) }
#endif

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
