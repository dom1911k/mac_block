import Foundation
import Darwin
import IntentCore

// intentmode: the command line. The build signs packages with it, and the tests press the screen's buttons with it.
// It can do nothing that the screen can't.

func stop(_ m: String) -> Never {
    FileHandle.standardError.write(Data((m + "\n").utf8))
    exit(1)
}
let args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: "--" + name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
/// The owner's long password, from GitHub's secrets. Never as an argument, because other programs could read that.
func signingKeys() throws -> (privateKey: Data, publicKey: Data) {
    guard let p = ProcessInfo.processInfo.environment["INTENTMODE_SIGNING_PASSWORD"] else { throw IntentError("INTENTMODE_SIGNING_PASSWORD isn't set") }
    return try PackageTool.keys(password: p)
}

do {
    switch args.first {
    case nil, "help", "--help":
        print("""
        intentmode status                     what's open now
        intentmode send <command> [--door …] [--text …] [--place …] [--id …] [--user …]
        intentmode public-key                 the public key of INTENTMODE_SIGNING_PASSWORD
        intentmode sign <folder> --version … --changelog …
        intentmode verify <folder> --key <file>
        """)
    case "--version": print(BuildInfo.version)
    case "public-key": print(try signingKeys().publicKey.base64EncodedString())
    case "sign":
        guard args.count > 1, let version = option("version") else { stop("intentmode sign <folder> --version … --changelog …") }
        try PackageTool.sign(root: args[1], version: version, changelog: option("changelog") ?? "", privateKey: signingKeys().privateKey)
    case "verify":
        guard args.count > 1, let key = option("key") else { stop("intentmode verify <folder> --key <file>") }
        print("version \(try PackageTool.verify(root: args[1], publicKey: PackageTool.loadKey(key)).version) is signed correctly")
    case "status", "send":
        guard args[0] == "status" || args.count > 1 else { stop("intentmode send <command>") }
        let r = try IPCClient.send(IPCRequest(args[0] == "status" ? "status" : args[1], door: option("door"), text: option("text"), place: option("place"), id: option("id"), user: option("user")))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        print(String(decoding: try encoder.encode(r), as: UTF8.self))
        exit(r.ok ? 0 : 1)
    default: stop("unknown command. See: intentmode help")
    }
} catch { stop("\(error)") }
