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

/// Generic error thrown by the fakes when asked to fail.
struct FakeError: Error, Equatable {}

/// Fake battery: returns fixed readings or follows the `CHIE` of a `FakeSMC`.
final class FakeBattery: BatterySource {
    /// Percentage returned by every reading.
    var percentage: Int
    /// If not `nil`, `onBattery` is derived from its `CHIE` (`08` = on battery).
    var smc: FakeSMC?
    /// Value of `onBattery` when there is no `smc`.
    var onBattery: Bool
    /// If not `nil`, reading number n (from 1) and the following ones throw `FakeError`.
    var failFromRead: Int?
    /// Readings made so far.
    private(set) var reads = 0

    init(percentage: Int = 80, onBattery: Bool = false, smc: FakeSMC? = nil) {
        self.percentage = percentage
        self.onBattery = onBattery
        self.smc = smc
    }

    func read() throws -> BatteryReading {
        reads += 1
        if let failFromRead, reads >= failFromRead { throw FakeError() }
        let runningOnBattery = smc.map { $0.keys["CHIE"] == [0x08] } ?? onBattery
        return BatteryReading(percentage: percentage, chargerConnected: true, onBattery: runningOnBattery)
    }
}
