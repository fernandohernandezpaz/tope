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
    /// Forced discharge in progress, or `nil` if there is none.
    public private(set) var discharge: DischargeState?
    /// Whether the daemon must also run the cycle every 2 s.
    ///
    /// `true` while the closed-lid mode is enabled and the adapter is cut off
    /// or the sleep is disabled: in that state neither unplugging nor plugging
    /// in the charger sends a power-source notification, so only polling
    /// notices them.
    public private(set) var fastPoll = false

    private let config: Config
    private let chie: CHIEControl
    private let battery: BatterySource
    private let native: NativeLimitAccess
    private let logger: Logger
    private let saveCalibration: (CalibrationState?) -> Void
    private let saveDischarge: (DischargeState?) -> Void
    private let blockSleep: (Bool) -> Void
    private let now: () -> Date
    private let environment: () -> Environment
    private let sleep: SleepControl?
    /// Whether the optional closed-lid mode is enabled (`tope tapa activar`).
    private let closedLidEnabled: Bool
    /// The firmware charge band, or `nil` if this Mac or the caller has none.
    private let firmware: FirmwareLimitAccess?
    /// Consecutive cycles in which checking the firmware band failed.
    private var firmwareFailures = 0
    /// Whether this controller disabled the system sleep and has not restored it yet.
    private var sleepDisabled = false
    /// Consecutive cycles in which `Environment.keepAwake` held; any other reading resets it.
    private var keepAwakeReads = 0

    /// Creates the controller.
    ///
    /// - Parameters:
    ///   - config: ceiling and floor.
    ///   - chie: control of the adapter.
    ///   - battery: source of readings.
    ///   - native: Apple's native limit.
    ///   - logger: destination of the log messages.
    ///   - calibration: calibration to resume, or `nil`.
    ///   - closedLidEnabled: whether the optional closed-lid mode is enabled. With
    ///     `false` the cycle never reads `environment` nor touches the sleep;
    ///     start and stop still restore it.
    ///   - saveCalibration: persists each phase change; receives `nil` when it ends.
    ///   - blockSleep: keeps the Mac awake on inactivity (`true`) or lets it sleep (`false`).
    ///   - now: clock, injectable for tests.
    ///   - environment: reads the closed-lid signals.
    ///   - sleep: disables and restores the system sleep; `nil` turns the
    ///     closed-lid mode off.
    ///   - firmware: the firmware charge band; `nil` never uses it.
    ///   - discharge: forced discharge to resume, or `nil`.
    ///   - saveDischarge: persists the discharge; receives `nil` when it ends.
    public init(config: Config, chie: CHIEControl, battery: BatterySource,
                native: NativeLimitAccess, logger: Logger,
                calibration: CalibrationState? = nil,
                closedLidEnabled: Bool = false,
                saveCalibration: @escaping (CalibrationState?) -> Void = { _ in },
                blockSleep: @escaping (Bool) -> Void = { _ in },
                now: @escaping () -> Date = Date.init,
                environment: @escaping () -> Environment = {
                    Environment(lidClosed: false, externalDisplay: false, physicalCharger: false)
                },
                sleep: SleepControl? = nil,
                firmware: FirmwareLimitAccess? = nil,
                discharge: DischargeState? = nil,
                saveDischarge: @escaping (DischargeState?) -> Void = { _ in }) {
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
        self.closedLidEnabled = closedLidEnabled
        self.firmware = firmware
        self.discharge = discharge
        self.saveDischarge = saveDischarge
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
            if method == .firmware {
                removeFirmwareBand(reason: "calibración")
                method = .chie
            }
            blockSleep(true)
            logger.info("calibración: fase \(calibration.phase.rawValue)")
        }
    }

    /// Chooses the method and, if it is native, sets the limit (falling back to `CHIE`).
    private func applyMethod() {
        method = chooseMethod(config: config, nativeSupported: native.isSupported,
                              firmwareSupported: firmware?.isSupported ?? false)
        if method == .firmware {
            do {
                try firmware?.set(upper: config.ceiling, lower: config.floor)
                firmwareFailures = 0
                logger.info("método: firmware, banda \(config.floor)-\(config.ceiling)%")
                return
            } catch {
                logger.error("banda del firmware falló (\(error)); se usa CHIE")
                method = .chie
            }
        }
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
        defer { updateFastPoll() }
        if runDischarge(reason: reason) { return }
        if method == .firmware {
            reconcileFirmwareBand()
            return
        }
        // With the native limit, macOS stops charging by itself.
        guard method == .chie else { return }
        do {
            try runCycle(reason: reason)
        } catch {
            logger.error("ciclo: \(error)")
            connect(reason: "ciclo tras error")
        }
    }

    /// Runs the forced discharge, if there is one and no calibration is active.
    ///
    /// Keeps the adapter cut off until the battery reaches the target, whatever
    /// the method: the firmware band and the native limit only stop charging.
    /// Before sleeping it reconnects, so the Mac never sleeps cut off; the next
    /// wake cuts it off again.
    ///
    /// - Returns: `true` if the discharge is still active, so the method must
    ///   not run in this tick.
    private func runDischarge(reason: TickReason?) -> Bool {
        guard let discharge, calibration == nil else { return false }
        do {
            let reading = try battery.read()
            let current = try chie.read()
            if discharge.finished(percentage: reading.percentage) {
                if current != .connected { try chie.set(.connected) }
                self.discharge = nil
                saveDischarge(nil)
                logger.info("descarga terminada a \(reading.percentage)%")
                return false
            }
            if sleepDisabled { try restoreSleep() }
            let wanted: AdapterState = reason == .sleep ? .connected : .cutOff
            if wanted != current {
                try chie.set(wanted)
                logger.info(wanted == .cutOff
                    ? "descarga: cortado a \(reading.percentage)%, objetivo \(discharge.target)%"
                    : "descarga: conectado para dormir a \(reading.percentage)%")
            }
        } catch {
            logger.error("descarga: \(error)")
            connect(reason: "descarga tras error")
        }
        return true
    }

    /// Rewrites the firmware band if it is no longer the configured one.
    ///
    /// The firmware keeps the charge by itself, also asleep; the daemon only
    /// checks every cycle that nothing reset the band. After two failed cycles
    /// in a row it falls back to `CHIE`, so the ceiling is never left unguarded.
    private func reconcileFirmwareBand() {
        guard let firmware else { return }
        let wanted = FirmwareBand(upper: config.ceiling, lower: config.floor)
        do {
            if try firmware.current() != wanted {
                try firmware.set(upper: wanted.upper, lower: wanted.lower)
                logger.info("firmware: banda restaurada")
            }
            firmwareFailures = 0
        } catch {
            firmwareFailures += 1
            logger.error("firmware: \(error)")
            if firmwareFailures >= 2 {
                removeFirmwareBand(reason: "firmware")
                method = .chie
                logger.info("método: CHIE, tope \(config.ceiling)%, piso \(config.floor)%")
            }
        }
    }

    /// Turns the firmware band off, so the Mac charges normally, and logs a failure.
    private func removeFirmwareBand(reason: String) {
        guard let firmware, firmware.isSupported else { return }
        do {
            try firmware.remove()
        } catch {
            logger.error("\(reason): no se pudo quitar la banda del firmware: \(error)")
        }
    }

    /// Recomputes `fastPoll` from the adapter state left by the cycle.
    private func updateFastPoll() {
        guard closedLidEnabled, method == .chie else { fastPoll = false; return }
        // A failed read counts as cut off: polling more often is the safe side.
        fastPoll = sleepDisabled || (try? chie.read()) != .connected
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

    /// Applies the hysteresis with the current percentage and `CHIE` state, the
    /// closed-lid rules if the mode is enabled and, before sleeping, the tolerance rule.
    private func runCycle(reason: TickReason?) throws {
        let reading = try battery.read()
        let current = try chie.read()
        // With the mode off the environment is never read, so the cycle never
        // runs `pmset`.
        let environment = closedLidEnabled && sleep != nil ? self.environment() : nil
        let keepAwake = environment?.keepAwake ?? false
        keepAwakeReads = keepAwake ? keepAwakeReads + 1 : 0
        // The sleep must never stay disabled once the conditions fail (the Mac
        // in a backpack). It goes before the hard floor, which returns early.
        if !keepAwake && sleepDisabled {
            try restoreSleep()
            logger.info("tapa: reposo restaurado")
        }
        // Hard floor: at 10% or less the adapter is always reconnected, in any
        // mode, calibration included.
        if reading.percentage <= hardFloor {
            if current != .connected {
                try chie.set(.connected)
                logger.info("suelo duro: conectado a \(reading.percentage)%")
            }
            return
        }
        // The calibration ignores the closed-lid rules and never disables the
        // sleep: closing the lid sleeps the Mac and pauses it, as the design says.
        if try runCalibration(percentage: reading.percentage, current: current) { return }

        let wanted = decide(percentage: reading.percentage, config: config, current: current)
        if wanted != current {
            try setAdapter(wanted, keepAwake: keepAwake)
            logger.info("\(wanted == .cutOff ? "cortado" : "conectado") a \(reading.percentage)%")
        } else if wanted == .cutOff, keepAwake, !sleepDisabled, let environment,
                  !environment.lidClosed, keepAwakeReads >= 2 {
            // Already cut off with display and charger: disable the sleep now,
            // with the lid open, so closing it later never comes too late. Two
            // readings in a row, because the charger signal drops for about
            // 600 ms while plugging it in. With the lid closed nothing is done:
            // the kernel is already sleeping the Mac, and waking it in DarkWake
            // would leave the display black.
            try sleep?.disable()
            sleepDisabled = true
            logger.info("tapa: reposo desactivado")
        }
        // While asleep the daemon only acts on the short wakes, so charging can
        // overshoot the ceiling; cutting off from ceiling − `sleepMargin` keeps
        // it within the approved tolerance (ceiling + 10). Not while keeping the
        // Mac awake with the lid closed, so it is never left asleep and cut off
        // there; with the lid open the Mac can still sleep while charging.
        let keepingAwakeLidClosed = keepAwake && environment?.lidClosed == true
        if reason == .sleep, !keepingAwakeLidClosed,
           shouldCutBeforeSleep(percentage: reading.percentage, config: config, current: wanted) {
            try chie.set(.cutOff)
            logger.info("dormir: cortado a \(reading.percentage)% (tolerancia)")
        }
    }

    /// Sets the adapter, wrapping it with the sleep control while keeping the Mac awake.
    ///
    /// - Important: While keeping the Mac awake the sleep is disabled **before**
    ///   cutting off (if disabling fails, the cut never happens) and restored
    ///   **after** reconnecting.
    private func setAdapter(_ state: AdapterState, keepAwake: Bool) throws {
        if state == .cutOff && keepAwake && !sleepDisabled {
            try sleep?.disable()
            sleepDisabled = true
            logger.info("tapa: reposo desactivado")
        }
        try chie.set(state)
        if state == .connected && (keepAwake || sleepDisabled) {
            let wasDisabled = sleepDisabled
            try restoreSleep()
            if wasDisabled { logger.info("tapa: reposo restaurado") }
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
        removeFirmwareBand(reason: "detención")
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
