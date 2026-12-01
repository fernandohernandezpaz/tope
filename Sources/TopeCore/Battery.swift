// Reads the percentage and the power source of the internal battery.

import Foundation
import IOKit.ps

/// One reading of the battery state.
public struct BatteryReading: Equatable, Sendable {
    /// Current charge, from 0 to 100.
    public let percentage: Int
    /// `true` if macOS sees a power adapter connected.
    public let chargerConnected: Bool
    /// `true` if the Mac draws from the battery ("Battery Power").
    public let onBattery: Bool

    /// Creates a reading.
    ///
    /// - Parameters:
    ///   - percentage: current charge, from 0 to 100.
    ///   - chargerConnected: whether macOS sees an adapter connected.
    ///   - onBattery: whether the Mac draws from the battery.
    public init(percentage: Int, chargerConnected: Bool, onBattery: Bool) {
        self.percentage = percentage
        self.chargerConnected = chargerConnected
        self.onBattery = onBattery
    }
}

/// Source of battery readings.
///
/// It is a protocol so the logic can be tested with a fake battery.
public protocol BatterySource {
    /// Reads the current battery state.
    ///
    /// - Returns: the reading.
    /// - Throws: an error if it could not be read.
    func read() throws -> BatteryReading
}

/// Errors of the battery reading.
public enum BatteryError: Error, Equatable {
    /// The internal battery was not found or its description lacks the capacity.
    case noData
}

/// Real battery reading through `IOPSCopyPowerSourcesInfo` (does not require root).
public struct IOPSBattery: BatterySource {
    /// Creates the reader.
    public init() {}

    /// Reads the internal battery among the system power sources.
    ///
    /// - Throws: `BatteryError.noData` if there is no internal battery or its capacity is missing.
    public func read() throws -> BatteryReading {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { throw BatteryError.noData }
        // Look for the internal battery among the sources: UPSs and other
        // external batteries also show up in the list.
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            // Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): with `CHIE = 08`
            // this returns nil even with the charger plugged in.
            let adapter = IOPSCopyExternalPowerAdapterDetails() != nil
            return try Self.parse(description, adapter: adapter)
        }
        throw BatteryError.noData
    }

    /// Turns the IOPS description of a source into a reading.
    ///
    /// It is the pure part of `read()`, split out so it can be tested.
    ///
    /// - Parameters:
    ///   - description: description of the internal battery (`IOPSGetPowerSourceDescription`).
    ///   - adapter: whether `IOPSCopyExternalPowerAdapterDetails` returned an adapter.
    /// - Returns: the reading.
    /// - Throws: `BatteryError.noData` if `Current Capacity` is missing.
    public static func parse(_ description: [String: Any], adapter: Bool) throws -> BatteryReading {
        guard let percentage = description[kIOPSCurrentCapacityKey] as? Int else {
            throw BatteryError.noData
        }
        let state = description[kIOPSPowerSourceStateKey] as? String
        return BatteryReading(
            percentage: percentage,
            chargerConnected: adapter,
            onBattery: state == kIOPSBatteryPowerValue
        )
    }
}
