// Firmware charge band: the SMC keeps the charge between two percentages by
// itself, with the charger connected and without cutting off the adapter.

import Foundation

/// A charge band programmed in the firmware.
public struct FirmwareBand: Equatable, Sendable {
    /// Percentage at which the firmware stops charging.
    public let upper: Int
    /// Percentage at which the firmware charges again.
    public let lower: Int

    /// Creates a band.
    public init(upper: Int, lower: Int) {
        self.upper = upper
        self.lower = lower
    }
}

/// Errors of the firmware band.
public enum FirmwareLimitError: Error, Equatable {
    /// A key did not read back the value just written.
    case notReflected(key: String, read: [UInt8])
}

/// The firmware charge band.
///
/// It is a protocol so the controller can be tested without hardware; the
/// real implementation is `SMCFirmwareLimit`.
public protocol FirmwareLimitAccess: AnyObject {
    /// Whether this Mac exposes the three keys of the band.
    var isSupported: Bool { get }
    /// Programs and activates the band, reading back every key.
    ///
    /// - Throws: `FirmwareLimitError` or `SMCError`; the band is left off.
    func set(upper: Int, lower: Int) throws
    /// The active band, or `nil` if it is off.
    func current() throws -> FirmwareBand?
    /// Turns the band off and clears it, so the Mac charges normally.
    func remove() throws
}

/// The band through the `bfF0`, `bfD0` and `bfE0` SMC keys.
// Verified on 2026-12-02 on macOS 26.7.3 (firmware 20457.41.3, M4 Pro): root
// can write them. With the band at 75/74, the battery at 75% and the charger
// connected (`CHIE = 00`), the current stayed at 0 mA for 4 minutes; with
// 70/65 it discharged at about −1.5 A. `bfD0` and `bfE0` are ui32 in %, written
// little-endian (unlike other ui32 keys); `bfF0` is 00 off and 02 on. The
// order off → upper → lower → on is the one other limiters use.
public final class SMCFirmwareLimit: FirmwareLimitAccess {
    private let smc: SMCAccess
    static let activationKey = "bfF0"
    static let upperKey = "bfD0"
    static let lowerKey = "bfE0"
    static let on: UInt8 = 0x02

    /// Creates the band over an SMC connection.
    public init(smc: SMCAccess) {
        self.smc = smc
    }

    public var isSupported: Bool {
        (try? smc.read(Self.activationKey).count) == 1
            && (try? smc.read(Self.upperKey).count) == 4
            && (try? smc.read(Self.lowerKey).count) == 4
    }

    public func set(upper: Int, lower: Int) throws {
        do {
            try write(Self.activationKey, [0])
            try write(Self.upperKey, Self.encode(upper))
            try write(Self.lowerKey, Self.encode(lower))
            try write(Self.activationKey, [Self.on])
        } catch {
            // Never leave a half-written band active.
            try? smc.write(Self.activationKey, [0])
            throw error
        }
    }

    public func current() throws -> FirmwareBand? {
        guard try smc.read(Self.activationKey) == [Self.on] else { return nil }
        return FirmwareBand(upper: Self.decode(try smc.read(Self.upperKey)),
                            lower: Self.decode(try smc.read(Self.lowerKey)))
    }

    public func remove() throws {
        try write(Self.activationKey, [0])
        try write(Self.upperKey, Self.encode(0))
        try write(Self.lowerKey, Self.encode(0))
    }

    /// Writes a key and checks that it reads back the same bytes.
    private func write(_ key: String, _ bytes: [UInt8]) throws {
        try smc.write(key, bytes)
        let read = try smc.read(key)
        guard read == bytes else { throw FirmwareLimitError.notReflected(key: key, read: read) }
    }

    static func encode(_ value: Int) -> [UInt8] {
        let v = UInt32(clamping: value)
        return [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8(v >> 24)]
    }

    static func decode(_ bytes: [UInt8]) -> Int {
        bytes.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
    }
}
