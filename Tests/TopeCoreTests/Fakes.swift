// Fake implementations of the TopeCore protocols, shared by the tests.

import Foundation
@testable import TopeCore

/// In-memory SMC that records every write so tests can check their order.
final class FakeSMC: SMCAccess {
    /// Current value of each key.
    var keys: [String: [UInt8]]
    /// Writes received, in order, including the ignored ones.
    var writes: [(key: String, bytes: [UInt8])] = []
    /// Writes as text (`CHIE=08`), in the same list as the calls of `FakeSleep`,
    /// so tests can check their relative order.
    var events: [String] = []
    /// If `true`, records writes but does not change the value (an SMC that does not apply them).
    var ignoreWrites = false
    /// If not `nil`, `write` throws this error without recording anything.
    var writeError: Error?
    /// Bits OR-ed into the first byte of every `CHIE` read, like the bits the SMC sets by itself.
    var extraReadBits: UInt8 = 0
    /// Keys whose writes are recorded but not applied, like keys the SMC refuses quietly.
    var ignoredKeys: Set<String> = []

    init(keys: [String: [UInt8]] = ["CHIE": [0x00]]) {
        self.keys = keys
    }

    func read(_ key: String) throws -> [UInt8] {
        guard var value = keys[key] else { throw SMCError.keyNotFound(key) }
        if key == "CHIE", !value.isEmpty { value[0] |= extraReadBits }
        return value
    }

    func write(_ key: String, _ bytes: [UInt8]) throws {
        if let writeError { throw writeError }
        writes.append((key, bytes))
        events.append("\(key)=" + bytes.map { String(format: "%02x", $0) }.joined())
        if !ignoreWrites && !ignoredKeys.contains(key) { keys[key] = bytes }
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

/// Fake native limit: records the requested limit and can fail on request.
final class FakeNativeLimit: NativeLimitAccess {
    var isSupported: Bool
    /// Last limit set, or `nil` if `set` was never called successfully.
    private(set) var limit: Int?
    /// Whether `remove` was called.
    private(set) var removed = false
    /// If not `nil`, `set` throws this error.
    var setError: Error?

    init(isSupported: Bool = false) {
        self.isSupported = isSupported
    }

    func set(_ limit: Int) throws {
        if let setError { throw setError }
        self.limit = limit
    }

    func remove() throws {
        removed = true
    }
}

/// Fake logger that keeps every message in memory.
final class FakeLogger: Logger {
    private(set) var infos: [String] = []
    private(set) var errors: [String] = []
    /// All messages, in order.
    var all: [String] { lines }
    private var lines: [String] = []

    func info(_ message: String) {
        infos.append(message)
        lines.append(message)
    }

    func error(_ message: String) {
        errors.append(message)
        lines.append(message)
    }
}

/// Fake sleep control that records its calls in the event list of a `FakeSMC`.
final class FakeSleep: SleepControl {
    private let smc: FakeSMC

    init(smc: FakeSMC) {
        self.smc = smc
    }

    /// If `true`, `disable` throws `FakeError` without recording anything.
    var disableFails = false
    /// If `true`, `restore` throws `FakeError` without recording anything.
    var restoreFails = false

    func disable() throws {
        if disableFails { throw FakeError() }
        smc.events.append("disable")
    }

    func restore() throws {
        if restoreFails { throw FakeError() }
        smc.events.append("restore")
    }
}
