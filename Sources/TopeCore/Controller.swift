// Control loop of the daemon: start, periodic tick and stop.
// Log messages are in Spanish: the log is what the user reads.

import Foundation

/// Apple's native charge limit.
///
/// It is a protocol so the controller can be tested without PowerUI; the real
/// implementation is `PowerUILimit`.
public protocol NativeLimitAccess: AnyObject {
    /// Whether the system supports the native limit (`isMCLSupported`).
    var isSupported: Bool { get }
    /// Sets the native limit and checks that it was applied.
    ///
    /// - Parameter limit: maximum percentage.
    /// - Throws: an error if the call fails or the value is not reflected.
    func set(_ limit: Int) throws
    /// Removes the native limit (back to 100%).
    ///
    /// - Throws: an error if the call fails.
    func remove() throws
}

/// Why a tick runs outside the 60-second timer.
///
/// The raw value is the word written in the log, in Spanish.
public enum TickReason: String, Sendable {
    /// The system is about to sleep (`kIOMessageSystemWillSleep`).
    case sleep = "dormir"
    /// The system woke up, including the short Power Nap wakes (`kIOMessageSystemHasPoweredOn`).
    case wake = "despertar"
}

/// Percentage at or below which the adapter is always reconnected.
let hardFloor = 10

/// Keeps the battery between floor and ceiling.
///
/// It has no concurrency annotations: the daemon only uses it from the main
/// queue (see `main.swift`).
public final class Controller {
    /// Method in use.
    public private(set) var method: Method = .chie
    /// Calibration in progress, or `nil` in the normal cycle.
    public private(set) var calibration: CalibrationState?

    private let config: Config
    private let chie: CHIEControl
    private let battery: BatterySource
    private let native: NativeLimitAccess
    private let logger: Logger
    private let saveCalibration: (CalibrationState?) -> Void
    private let blockSleep: (Bool) -> Void
    private let now: () -> Date
    private let environment: () -> Environment
    private let sleep: SleepControl?
    /// Whether this controller disabled the system sleep and has not restored it yet.
    private var sleepDisabled = false

    /// Creates the controller.
    ///
    /// - Parameters:
    ///   - config: ceiling and floor.
    ///   - chie: control of the adapter.
    ///   - battery: source of readings.
    ///   - native: Apple's native limit.
    ///   - logger: destination of the log messages.
    ///   - calibration: calibration to resume, or `nil`.
    ///   - saveCalibration: persists each phase change; receives `nil` when it ends.
    ///   - blockSleep: keeps the Mac awake on inactivity (`true`) or lets it sleep (`false`).
    ///   - now: clock, injectable for tests.
    ///   - environment: reads the closed-lid signals; by default the mode is off.
    ///   - sleep: disables and restores the system sleep; `nil` turns the
    ///     closed-lid mode off.
    public init(config: Config, chie: CHIEControl, battery: BatterySource,
                native: NativeLimitAccess, logger: Logger,
                calibration: CalibrationState? = nil,
                saveCalibration: @escaping (CalibrationState?) -> Void = { _ in },
                blockSleep: @escaping (Bool) -> Void = { _ in },
                now: @escaping () -> Date = Date.init,
                environment: @escaping () -> Environment = {
                    Environment(lidClosed: false, externalDisplay: false, physicalCharger: false)
                },
                sleep: SleepControl? = nil) {
        self.config = config
        self.chie = chie
        self.battery = battery
        self.native = native
        self.logger = logger
        self.calibration = calibration
        self.saveCalibration = saveCalibration
        self.blockSleep = blockSleep
        self.now = now
        self.environment = environment
        self.sleep = sleep
    }

    /// Starts the daemon: leaves the adapter connected before anything else.
    ///
    /// - Important: Writing `CHIE = 00` is the first write and must stay first:
    ///   a previous run killed with `kill -9` may have left an orphaned `08`.
    ///   Before it, the previous value is only read, to log it. Then it chooses
    ///   the method; if the native limit fails, it falls back to `CHIE`.
    public func start() {
        if let previous = try? chie.read() {
            logger.info("arranque: CHIE estaba en \(previous == .connected ? "00" : "08")")
        }
        connect(reason: "arranque")
        applyMethod()
        if let calibration {
            // The discharge needs `CHIE`, so the native limit is removed while
            // calibrating and set again when it ends.
            if method == .native {
                do { try native.remove() } catch { logger.error("no se pudo quitar el límite nativo: \(error)") }
                method = .chie
            }
            blockSleep(true)
            logger.info("calibración: fase \(calibration.phase.rawValue)")
        }
    }

    /// Chooses the method and, if it is native, sets the limit (falling back to `CHIE`).
    private func applyMethod() {
        method = chooseMethod(config: config, nativeSupported: native.isSupported)
        if method == .native {
            do {
                try native.set(config.ceiling)
                logger.info("método: límite nativo en \(config.ceiling)%")
            } catch {
                logger.error("límite nativo falló (\(error)); se usa CHIE")
                method = .chie
            }
        }
        if method == .chie {
            logger.info("método: CHIE, tope \(config.ceiling)%, piso \(config.floor)%")
        }
    }

    /// Runs one control cycle: every 60 s, before sleeping and on waking.
    ///
    /// With the native method it does nothing. With the `CHIE` method it reads the battery and `CHIE`, applies `decide`
    /// and writes only if the state changes. Before sleeping it also cuts off
    /// from ceiling − `sleepMargin`.
    /// - Important: If anything fails, it logs the error and tries to leave the
    ///   adapter connected, so a failure never leaves an orphaned `08`.
    ///
    /// - Parameter reason: if not `nil`, it first logs the reason, the percentage
    ///   and the `CHIE` state, whatever the method. That line shows in the log
    ///   that the short wakes reach the daemon.
    public func tick(reason: TickReason? = nil) {
        if let reason { logState(reason) }
        // With the native limit, macOS stops charging by itself.
        guard method == .chie else { return }
        do {
            try runCycle(reason: reason)
        } catch {
            logger.error("ciclo: \(error)")
            connect(reason: "ciclo tras error")
        }
    }

    /// Logs a line such as `despertar: 78%, conectado`.
    private func logState(_ reason: TickReason) {
        do {
            let reading = try battery.read()
            let state = try chie.read() == .connected ? "conectado" : "cortado"
            logger.info("\(reason.rawValue): \(reading.percentage)%, \(state)")
        } catch {
            logger.error("\(reason.rawValue): no se pudo leer el estado: \(error)")
        }
    }

    /// Applies the hysteresis with the current percentage and `CHIE` state and,
    /// before sleeping, the tolerance rule.
    private func runCycle(reason: TickReason?) throws {
        let reading = try battery.read()
        var current = try chie.read()
        // Hard floor: at 10% or less the adapter is always reconnected, in any
        // mode, calibration included.
        if reading.percentage <= hardFloor {
            if current != .connected {
                try chie.set(.connected)
                logger.info("suelo duro: conectado a \(reading.percentage)%")
            }
            return
        }
        let closedLid = sleep != nil && environment().closedLidMode
        // Out of the closed-lid mode the sleep must never stay disabled.
        if !closedLid && sleepDisabled {
            try restoreSleep()
            logger.info("tapa: reposo restaurado")
        }
        // The calibration ignores the closed-lid rules: closing the lid sleeps
        // the Mac and pauses it, as the design says.
        if try runCalibration(percentage: reading.percentage, current: current) { return }

        // Entering the mode with the adapter already cut off and the sleep
        // still enabled: reconnect first, then let the cycle decide.
        if closedLid && current == .cutOff && !sleepDisabled {
            try setAdapter(.connected, closedLid: true)
            logger.info("tapa cerrada: se reconecta")
            current = .connected
        }
        let wanted = decide(percentage: reading.percentage, config: config, current: current)
        if wanted != current {
            try setAdapter(wanted, closedLid: closedLid)
            logger.info("\(wanted == .cutOff ? "cortado" : "conectado") a \(reading.percentage)%")
        }
        // While asleep the daemon only acts on the short wakes, so charging can
        // overshoot the ceiling; cutting off from ceiling − `sleepMargin` keeps
        // it within the approved tolerance (ceiling + 10). Not in the closed-lid
        // mode, so the Mac is never left asleep and cut off with the lid closed.
        if reason == .sleep, !closedLid,
           shouldCutBeforeSleep(percentage: reading.percentage, config: config, current: wanted) {
            try chie.set(.cutOff)
            logger.info("dormir: cortado a \(reading.percentage)% (tolerancia)")
        }
    }

    /// Sets the adapter, wrapping it with the sleep control in the closed-lid mode.
    ///
    /// - Important: In the closed-lid mode the sleep is disabled **before**
    ///   cutting off (if disabling fails, the cut never happens) and restored
    ///   **after** reconnecting.
    private func setAdapter(_ state: AdapterState, closedLid: Bool) throws {
        if state == .cutOff && closedLid {
            try sleep?.disable()
            sleepDisabled = true
        }
        try chie.set(state)
        if state == .connected && (closedLid || sleepDisabled) {
            try restoreSleep()
        }
    }

    /// Restores the system sleep, if there is a sleep control.
    private func restoreSleep() throws {
        guard let sleep else { return }
        try sleep.restore()
        sleepDisabled = false
    }

    /// Advances the calibration, if there is one, and sets the adapter its phase needs.
    ///
    /// - Returns: `true` if the calibration is still active, so the normal cycle
    ///   (which would reconnect at the floor) must not run in this tick.
    private func runCalibration(percentage: Int, current: AdapterState) throws -> Bool {
        guard let calibration else { return false }
        let next = calibration.next(percentage: percentage, now: now())
        if next != calibration {
            self.calibration = next
            saveCalibration(next)
            if let next {
                logger.info("calibración: fase \(next.phase.rawValue) a \(percentage)%")
            }
        }
        guard let active = self.calibration else {
            blockSleep(false)
            logger.info("calibración terminada")
            applyMethod()
            // Back to the normal cycle in this same tick (with `CHIE`).
            return method != .chie
        }
        if active.adapter != current {
            try chie.set(active.adapter)
        }
        return true
    }

    /// Stops the daemon leaving the adapter connected and the sleep unblocked.
    ///
    /// - Important: Called on SIGTERM, SIGINT and SIGHUP, and on exit after an error.
    public func stop() {
        connect(reason: "detención")
        blockSleep(false)
    }

    /// Writes `CHIE = 00`, then restores the system sleep, and logs the result.
    ///
    /// Used on start, on stop and after an error, so none of them can leave
    /// `08` or `SleepDisabled = 1` behind.
    private func connect(reason: String) {
        do {
            try chie.set(.connected)
            logger.info("\(reason): CHIE = 00")
        } catch {
            logger.error("\(reason): no se pudo escribir CHIE = 00: \(error)")
        }
        do {
            try restoreSleep()
        } catch {
            logger.error("\(reason): no se pudo restaurar el reposo: \(error)")
        }
    }
}
