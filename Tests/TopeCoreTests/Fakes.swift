// Fake implementations of the TopeCore protocols, shared by the tests.

import Foundation
@testable import TopeCore

/// In-memory SMC that records every write so tests can check their order.
final class FakeSMC: SMCAccess {
    /// Current value of each key.
    var keys: [String: [UInt8]]
    /// Writes received, in order, including the ignored ones.
    var writes: [(key: String, bytes: [UInt8])] = []
    /// If `true`, records writes but does not change the value (an SMC that does not apply them).
    var ignoreWrites = false
    /// If not `nil`, `write` throws this error without recording anything.
    var writeError: Error?

    init(keys: [String: [UInt8]] = ["CHIE": [0x00]]) {
        self.keys = keys
    }

    func read(_ key: String) throws -> [UInt8] {
        guard let value = keys[key] else { throw SMCError.keyNotFound(key) }
        return value
    }

    func write(_ key: String, _ bytes: [UInt8]) throws {
        if let writeError { throw writeError }
        writes.append((key, bytes))
        if !ignoreWrites { keys[key] = bytes }
    }
}
