// Reads the percentage and the power source of the internal battery.

import Foundation
import IOKit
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

/// Reads the closed-lid signals from the IOKit registry (does not require root).
///
/// Any signal that cannot be read counts as `false`, so in doubt the closed-lid
/// mode is off and the system sleep is never disabled.
///
/// - Returns: the current signals.
public func readEnvironment() -> Environment {
    Environment(
        lidClosed: registryProperty(serviceNamed: "IOPMrootDomain", "AppleClamshellState") as? Bool ?? false,
        externalDisplay: externalDisplayConnected(),
        physicalCharger: physicalChargerPlugged())
}

/// Whether the charger is physically plugged in.
// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): with `CHIE = 08` and the
// charger plugged in, `ExternalConnected` and `AppleRawExternalConnected` turn
// `No` and `IOPSCopyExternalPowerAdapterDetails` returns nil, but
// `AdapterDetails` keeps `Watts = 100`; unplugging the charger empties it.
func physicalChargerPlugged() -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard service != 0 else { return false }
    defer { IOObjectRelease(service) }
    let details = property(of: service, "AdapterDetails") as? [String: Any]
    return (details?["Watts"] as? Int ?? 0) > 0
}

/// Whether an external display is connected.
// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): the external framebuffers
// exist even with no display, but only publish `DisplayWidth` with one
// connected (1920 with a 1080p monitor).
func externalDisplayConnected() -> Bool {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &iterator) == KERN_SUCCESS
    else { return false }
    defer { IOObjectRelease(iterator) }
    var found = false
    while case let service = IOIteratorNext(iterator), service != 0 {
        if property(of: service, "external") as? Bool == true,
           (property(of: service, "DisplayWidth") as? Int ?? 0) > 0 {
            found = true
        }
        IOObjectRelease(service)
    }
    return found
}

/// Reads one property of the first service with the given name.
func registryProperty(serviceNamed name: String, _ key: String) -> Any? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching(name))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    return property(of: service, key)
}

/// Reads one property of a registry entry.
func property(of service: io_service_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
}
