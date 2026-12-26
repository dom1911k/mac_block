import Foundation
@_exported import KekkaiRules

public struct IntentError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

/// "3 h 5 min", "12 min", "40 s".
public func spoken(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s < 60 { return "\(s) s" }
    let m = s / 60
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}
