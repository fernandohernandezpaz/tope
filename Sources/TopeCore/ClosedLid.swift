// Closed-lid mode: keeps the Mac awake while the adapter is cut off with the lid closed.

import Foundation

/// Signals that decide the closed-lid mode.
public struct Environment: Equatable, Sendable {
    /// The lid is closed (`AppleClamshellState`).
    public let lidClosed: Bool
    /// An external display is in use.
    public let externalDisplay: Bool
    /// The charger is physically plugged in, even with the adapter cut off.
    public let physicalCharger: Bool

    /// Creates the signals.
    public init(lidClosed: Bool, externalDisplay: Bool, physicalCharger: Bool) {
        self.lidClosed = lidClosed
        self.externalDisplay = externalDisplay
        self.physicalCharger = physicalCharger
    }

    /// Whether the closed-lid mode applies: lid closed, external display and charger plugged in.
    ///
    /// With the lid closed, cutting off the adapter makes macOS think the Mac
    /// runs on battery and sleep it. Verified on 2026-11-30 on macOS 26.7.3
    /// (M4 Pro): "Entering Sleep state due to 'Clamshell Sleep' … Using Batt".
    public var closedLidMode: Bool {
        lidClosed && externalDisplay && physicalCharger
    }
}

/// Disables and restores the system sleep.
///
/// It is a protocol so the controller can be tested without `pmset`.
public protocol SleepControl: AnyObject {
    /// Disables the system sleep, lid closed included.
    ///
    /// - Throws: an error if it could not be disabled.
    func disable() throws
    /// Restores the system sleep.
    ///
    /// - Throws: an error if it could not be restored.
    func restore() throws
}

/// Errors of `PmsetSleep`.
public enum SleepControlError: Error, Equatable {
    /// `pmset` ended with the given status.
    case pmsetFailed(Int32)
}

/// Sleep control through `pmset -a disablesleep` (requires root).
///
/// - Important: Leaving `SleepDisabled = 1` behind is an anti-goal: the Mac would
///   never sleep, not even inside a backpack. Every path that ends the closed-lid
///   mode, starts or stops the daemon, `rescate` and `uninstall` call `restore()`.
public final class PmsetSleep: SleepControl {
    /// Creates the control.
    public init() {}

    /// Runs `pmset -a disablesleep 1`.
    public func disable() throws { try pmset("1") }

    /// Runs `pmset -a disablesleep 0`.
    public func restore() throws { try pmset("0") }

    private func pmset(_ value: String) throws {
        let status = try runWithoutRunLoop("/usr/bin/pmset", ["-a", "disablesleep", value])
        guard status == 0 else { throw SleepControlError.pmsetFailed(status) }
    }
}

/// Runs a program, discarding its output, and waits for it to end.
///
/// - Important: It must not wait with `Process.waitUntilExit()`, which runs the
///   current run loop while it waits. In the daemon, that delivered the
///   power-source notification caused by writing `CHIE = 00` in the middle of
///   `stop()`; its tick cut off again and the daemon exited with `CHIE = 08`
///   (seen on 2026-12-01 after a SIGTERM). A semaphore blocks without running it.
///
/// - Parameters:
///   - executable: absolute path of the program.
///   - arguments: its arguments.
/// - Returns: the exit status.
/// - Throws: the error from launching the program.
func runWithoutRunLoop(_ executable: String, _ arguments: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    try process.run()
    finished.wait()
    return process.terminationStatus
}
