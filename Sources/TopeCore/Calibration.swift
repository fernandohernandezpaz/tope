// Calibration mode: discharge to 15%, charge to 100%, hold one hour, back to the cycle.

import Foundation
import IOKit.pwr_mgt

/// Phase of a calibration. The raw value is the word shown to the user, in Spanish.
public enum CalibrationPhase: String, Codable, Sendable {
    /// The adapter is cut off until the battery reaches 15%.
    case discharge = "descarga"
    /// The adapter is connected until the battery reaches 100%.
    case charge = "carga"
    /// The adapter stays connected for one hour at 100%.
    case hold = "espera"
}

/// Current phase of a calibration and when it began.
public struct CalibrationState: Codable, Equatable, Sendable {
    /// Percentage at which the discharge ends.
    static let dischargeTarget = 15
    /// Percentage at which the charge ends.
    static let chargeTarget = 100
    /// Seconds the calibration holds at 100% (one wall-clock hour).
    static let holdSeconds: TimeInterval = 3600

    /// Current phase.
    public var phase: CalibrationPhase
    /// When the current phase began.
    public var since: Date

    /// Creates a calibration state.
    public init(phase: CalibrationPhase, since: Date) {
        self.phase = phase
        self.since = since
    }

    /// Computes the state after a new reading. It is pure.
    ///
    /// - Parameters:
    ///   - percentage: current charge.
    ///   - now: current time.
    /// - Returns: the next state (`since = now` when the phase changes), the
    ///   same state if nothing changes, or `nil` when the calibration ends.
    public func next(percentage: Int, now: Date) -> CalibrationState? {
        switch phase {
        case .discharge where percentage <= Self.dischargeTarget:
            return CalibrationState(phase: .charge, since: now)
        case .charge where percentage >= Self.chargeTarget:
            return CalibrationState(phase: .hold, since: now)
        case .hold where now.timeIntervalSince(since) >= Self.holdSeconds:
            return nil
        default:
            return self
        }
    }

    /// Adapter state the phase requires: cut off while discharging, connected otherwise.
    public var adapter: AdapterState {
        phase == .discharge ? .cutOff : .connected
    }

    /// Loads the saved calibration, so it survives a daemon or Mac restart.
    ///
    /// - Parameter url: path of `calibracion.json`.
    /// - Returns: the state, or `nil` if the file is missing or invalid.
    public static func load(from url: URL) -> CalibrationState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CalibrationState.self, from: data)
    }

    /// Saves the calibration atomically, creating the directory if it is missing.
    ///
    /// - Parameter url: path of `calibracion.json`.
    /// - Throws: the error from creating the directory or writing the file.
    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    /// Deletes the saved calibration, if any.
    ///
    /// - Parameter url: path of `calibracion.json`.
    public static func delete(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}

/// Keeps the Mac from sleeping on inactivity while a calibration runs.
///
/// Closing the lid still sleeps it; the calibration then pauses until it wakes.
/// If the process ends, macOS releases the assertion by itself.
public final class SleepAssertion {
    /// Name shown by `pmset -g assertions`; without accents so it is easy to grep.
    static let name = "tope: calibracion"

    private var id: IOPMAssertionID?

    /// Creates the assertion holder, initially inactive.
    public init() {}

    /// Creates or releases the assertion. It is idempotent.
    ///
    /// - Parameter active: `true` keeps the Mac awake; `false` releases the assertion.
    public func set(_ active: Bool) {
        if active, id == nil {
            var newID = IOPMAssertionID(0)
            // Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): these constants
            // import into Swift 6, and the assertion can be created without root.
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                Self.name as CFString, &newID)
            if result == kIOReturnSuccess { id = newID }
        } else if !active, let current = id {
            IOPMAssertionRelease(current)
            id = nil
        }
    }

    deinit {
        set(false)
    }
}
