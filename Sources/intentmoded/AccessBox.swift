import Foundation
import IntentCore

/// What is open right now, for the threads that answer name lookups.
final class AccessBox {
    struct Now {
        let access: Access
        /// Goes up whenever something closes. Answers that were on their way from before are thrown away.
        let generation: Int
        let filter: DomainMatcher
    }
    private let condition = NSCondition()
    private var access: Access
    private var generation = 0
    private var filter: DomainMatcher?

    init(_ access: Access) { self.access = access }

    /// Waits until the category filter is loaded, about a second after a start. Nothing is answered without it.
    var current: Now {
        condition.lock(); defer { condition.unlock() }
        while filter == nil { condition.wait() }
        return Now(access: access, generation: generation, filter: filter!)
    }
    func set(_ a: Access, generation g: Int) {
        condition.lock(); access = a; generation = g; condition.unlock()
    }
    func set(filter f: DomainMatcher) {
        condition.lock(); filter = f; condition.broadcast(); condition.unlock()
    }
}
