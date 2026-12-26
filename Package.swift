// swift-tools-version:5.9
//
// Intent Mode: the Mac's guard. GitHub builds it, see scripts/build.sh.
import PackageDescription

var targets: [Target] = [
    // The rules every Kekkai guard shares: pure functions, tested against contract/cases.
    .target(name: "KekkaiRules"),
    // Everything the Mac decides, also without touching the Mac: lists, the gate, firewall text, messages, packages.
    .target(name: "IntentCore", dependencies: ["KekkaiRules"]),
    .testTarget(name: "KekkaiRulesTests", dependencies: ["KekkaiRules"]),
    .testTarget(name: "IntentCoreTests", dependencies: ["IntentCore"]),
]
var products: [Product] = []

// The parts that touch the Mac. The rest can also be tested on Linux.
#if os(macOS)
products = ["intentmoded", "intentguard", "intentmode", "IntentScreen"].map { .executable(name: $0, targets: [$0]) }
targets += [
    // Root daemon: name lookups, firewall, programs, Chrome's settings, updates.
    .executableTarget(name: "intentmoded", dependencies: ["IntentCore"], linkerSettings: [
        .linkedFramework("SystemConfiguration"), .linkedFramework("Security"),
        .linkedFramework("OpenDirectory"), .linkedFramework("IOKit"),
    ]),
    // Tiny launcher that launchd runs. Starts the daemon and goes back to the old version when an update fails.
    .executableTarget(name: "intentguard", dependencies: ["IntentCore"]),
    // Command line, for building and testing.
    .executableTarget(name: "intentmode", dependencies: ["IntentCore"], linkerSettings: [.linkedFramework("Security")]),
    // What you see.
    .executableTarget(name: "IntentScreen", dependencies: ["IntentCore"], linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("SwiftUI")]),
]
#endif

let package = Package(name: "IntentMode", platforms: [.macOS(.v14)], products: products, targets: targets)
