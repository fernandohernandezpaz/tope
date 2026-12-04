// Entry point of `tope`: parses the arguments and wires up the real implementations.
// Everything printed is in Spanish: it is what the user sees.

import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import TopeCore

/// Writes a message to standard error.
func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

/// Prints the value of `CHIE` read back from the SMC.
func printCHIE(_ chie: CHIEControl) {
    do {
        let state = try chie.read()
        print(state == .connected ? "CHIE = 00 (conectado)" : "CHIE = 08 (cortado)")
    } catch {
        print("CHIE: no se pudo leer (\(error))")
    }
}

/// Turns the firmware charge band off, so the Mac charges normally without `tope`.
func removeFirmwareBand(smc: SMCAccess) {
    let firmware = SMCFirmwareLimit(smc: smc)
    guard firmware.isSupported else { return }
    do {
        try firmware.remove()
        print("Banda del firmware quitada")
    } catch {
        printError("tope: no se pudo quitar la banda del firmware: \(error)")
    }
}

/// Opens the real SMC or exits with code 1.
func openSMC() -> AppleSMC {
    do {
        return try AppleSMC()
    } catch {
        printError("tope: no se pudo abrir el SMC: \(error)")
        exit(1)
    }
}

/// Runs a program, discarding its output, and returns its exit status.
@discardableResult
func run(_ path: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    } catch {
        return -1
    }
}

/// Restores the system sleep (`pmset -a disablesleep 0`) and prints the result.
///
/// The closed-lid mode may have left `SleepDisabled = 1` if the daemon died
/// without stopping; `rescate` and `uninstall` must never leave it behind.
func restoreSystemSleep() {
    do {
        try PmsetSleep().restore()
        print("Reposo del sistema restaurado (SleepDisabled = 0)")
    } catch {
        printError("tope: no se pudo restaurar el reposo: \(error). "
                   + "Ejecuta «sudo pmset -a disablesleep 0»")
    }
}

/// Whether launchd has the daemon loaded (`launchctl print` exits with 0).
func daemonLoaded() -> Bool {
    run("/bin/launchctl", ["print", "system/\(Paths.label)"]) == 0
}

/// Restarts the daemon so it reloads the configuration.
func restartDaemon() {
    run("/bin/launchctl", ["kickstart", "-k", "system/\(Paths.label)"])
}

// MARK: - Status, set and help

/// Prints percentage, power source, charger, `CHIE`, method and limits. Does not require root.
func printStatus() {
    if let reading = try? IOPSBattery().read() {
        print("Batería: \(reading.percentage)%")
        print("Fuente: \(reading.onBattery ? "batería" : "corriente")")
        print("Cargador: \(reading.chargerConnected ? "conectado" : "no detectado")")
    } else {
        print("Batería: no se pudo leer")
    }
    // Reading the SMC does not require root; a failure is shown, not fatal.
    do {
        let state = try CHIEControl(smc: AppleSMC()).read()
        print("CHIE: \(state == .connected ? "00 (conectado)" : "08 (cortado)")")
    } catch {
        print("CHIE: no se pudo leer (\(error))")
    }
    let (config, problem) = Config.load(from: Paths.config)
    let firmware = (try? AppleSMC()).map { SMCFirmwareLimit(smc: $0) }
    let method = chooseMethod(config: config, nativeSupported: PowerUILimit().isSupported,
                              firmwareSupported: firmware?.isSupported ?? false)
    print("Método: \(method == .firmware ? "firmware" : method == .native ? "nativo" : "chie")")
    if let firmware, firmware.isSupported {
        if let band = try? firmware.current() {
            print("Banda del firmware: \(band.lower)-\(band.upper)% (activa)")
        } else {
            print("Banda del firmware: desactivada")
        }
    }
    print("Tope: \(config.ceiling)%, piso: \(config.floor)%"
          + (problem == nil ? "" : " (valores por defecto: no hay un config.json válido)"))
    print("Tapa cerrada: \(config.closedLid ? "activada" : "desactivada")")
    print("Servicio: \(daemonLoaded() ? "cargado" : "no cargado")")
    if let calibration = CalibrationState.load(from: Paths.calibration) {
        let time = calibration.since.formatted(date: .abbreviated, time: .shortened)
        print("Calibración: \(calibration.phase.rawValue) desde \(time)")
    }
    if let discharge = DischargeState.load(from: Paths.discharge) {
        print("Descarga: en curso hasta \(discharge.target)%")
    }
}

/// Saves the limits, keeping the closed-lid option, and restarts the daemon if it is loaded.
func saveLimits(ceiling: Int, floor: Int?) {
    do {
        let config = try Config.load(from: Paths.config).config
            .updatingLimits(ceiling: ceiling, floor: floor)
        try config.save(to: Paths.config)
        print("Guardado: tope \(config.ceiling)%, piso \(config.floor)%")
        if daemonLoaded() {
            restartDaemon()
            print("Servicio reiniciado con la configuración nueva")
        }
    } catch {
        printError("tope: no se pudo guardar la configuración: \(error)")
        exit(1)
    }
}

/// Enables or disables the closed-lid mode, keeping the limits, and restarts
/// the daemon if it is loaded.
func saveClosedLid(_ enabled: Bool) {
    do {
        var config = Config.load(from: Paths.config).config
        config.closedLid = enabled
        try config.save(to: Paths.config)
        print("Tapa cerrada: \(enabled ? "activada" : "desactivada")")
        if daemonLoaded() {
            restartDaemon()
            print("Servicio reiniciado con la configuración nueva")
        }
    } catch {
        printError("tope: no se pudo guardar la configuración: \(error)")
        exit(1)
    }
}

/// Prints the list of subcommands.
func printHelp() {
    print("""
    tope: mantiene la batería entre un piso y un tope.

    Comandos:
      tope estado                   muestra batería, CHIE, método y límites
      sudo tope fijar <tope> [piso] guarda los límites (tope 50–100, piso 20–tope−1;
                                    por defecto, piso = tope − 5)
      sudo tope descargar [objetivo]
                                    corta el adaptador hasta que la batería baje al
                                    objetivo (por defecto, el tope) y vuelve al ciclo
      sudo tope descargar cancelar  cancela la descarga en curso
      sudo tope instalar            instala el binario y el servicio
      sudo tope detener             detiene el servicio hasta «iniciar» o reiniciar
                                    y deja el adaptador conectado
      sudo tope iniciar             vuelve a arrancar el servicio detenido
      sudo tope desinstalar         quita el servicio y deja el adaptador conectado
      sudo tope rescate             emergencia: deja el adaptador conectado (CHIE = 00),
                                    quita la banda del firmware y deja el reposo activo
      sudo tope calibrar            calibra: 15% → 100% → una hora en 100% → ciclo normal
      sudo tope calibrar cancelar   cancela la calibración en curso
      sudo tope tapa activar|desactivar
                                    mantiene la Mac despierta con la tapa cerrada
                                    y un monitor (desactivado por defecto)
      sudo tope diagnostico [s]     corta y reconecta el adaptador para probarlo;
                                    mantiene el corte s segundos (0–120)
      tope servicio                 bucle de control (lo lanza launchd)
      tope ayuda                    muestra esta ayuda
    """)
}

// MARK: - Calibration

/// Starts a calibration: saves the discharge phase and restarts the daemon,
/// which runs it.
func startCalibration() {
    guard daemonLoaded() else {
        printError("tope: instala el servicio primero (sudo tope instalar)")
        exit(1)
    }
    if let current = CalibrationState.load(from: Paths.calibration) {
        print("Ya hay una calibración en curso: fase \(current.phase.rawValue)")
        exit(0)
    }
    do {
        try CalibrationState(phase: .discharge, since: Date()).save(to: Paths.calibration)
    } catch {
        printError("tope: no se pudo guardar la calibración: \(error)")
        exit(1)
    }
    restartDaemon()
    print("Calibración iniciada: descarga hasta 15%, carga hasta 100% y una hora en 100%")
}

/// Cancels the calibration and restarts the daemon if it is loaded.
func cancelCalibration() {
    CalibrationState.delete(at: Paths.calibration)
    if daemonLoaded() { restartDaemon() }
    print("Calibración cancelada; sigue el ciclo normal")
}

// MARK: - Forced discharge

/// Starts a forced discharge: saves the target and restarts the daemon, which
/// keeps the adapter cut off until the battery drops to it.
///
/// - Parameter target: percentage to reach; `nil` uses the configured ceiling.
func startDischarge(target: Int?) {
    guard daemonLoaded() else {
        printError("tope: instala el servicio primero (sudo tope instalar)")
        exit(1)
    }
    if let calibration = CalibrationState.load(from: Paths.calibration) {
        printError("tope: hay una calibración en curso (fase \(calibration.phase.rawValue)); "
                   + "cancélala antes con «sudo tope calibrar cancelar»")
        exit(1)
    }
    let target = target ?? Config.load(from: Paths.config).config.ceiling
    guard let reading = try? IOPSBattery().read() else {
        printError("tope: no se pudo leer la batería")
        exit(1)
    }
    guard reading.percentage > target else {
        print("La batería ya está en \(reading.percentage)%, no hace falta descargar hasta \(target)%")
        exit(0)
    }
    do {
        try DischargeState(target: target).save(to: Paths.discharge)
    } catch {
        printError("tope: no se pudo guardar la descarga: \(error)")
        exit(1)
    }
    restartDaemon()
    print("Descarga iniciada: de \(reading.percentage)% a \(target)% con el adaptador cortado")
    print("La Mac funciona con la batería aunque el cargador siga conectado; "
          + "al llegar a \(target)% vuelve el ciclo normal")
}

/// Cancels the forced discharge and restarts the daemon if it is loaded.
func cancelDischarge() {
    DischargeState.delete(at: Paths.discharge)
    if daemonLoaded() { restartDaemon() }
    print("Descarga cancelada; sigue el ciclo normal")
}

// MARK: - Install and uninstall

/// Installs the binary and the LaunchDaemon, and starts it.
func install() {
    let agents = findBatteryAgents()
    guard agents.isEmpty else {
        printError("tope: battery está instalado. Desactívalo antes con:")
        for agent in agents {
            // `/Users/<user>/Library/LaunchAgents/battery.plist` → `<user>`.
            let user = agent.pathComponents.dropLast(3).last ?? "<usuario>"
            printError("  launchctl bootout gui/$(id -u \(user)) \(agent.path) && rm \(agent.path)")
        }
        exit(1)
    }
    do {
        if daemonLoaded() {
            run("/bin/launchctl", ["bootout", "system/\(Paths.label)"])
            // `bootout` returns before launchd removes the service; the
            // `bootstrap` below fails until it is gone.
            guard waitUntil(timeout: 10, { !daemonLoaded() }) else {
                printError("tope: el servicio anterior no terminó de detenerse; vuelve a ejecutar «sudo tope instalar»")
                exit(1)
            }
            print("Servicio anterior detenido")
        }

        // `Bundle.main.executableURL` is absolute; `CommandLine.arguments[0]` may be relative.
        guard let source = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
            throw CocoaError(.fileNoSuchFile)
        }
        let manager = FileManager.default
        let binary = URL(fileURLWithPath: Paths.binary)
        try manager.createDirectory(
            at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        if source.path != binary.path {
            if manager.fileExists(atPath: binary.path) { try manager.removeItem(at: binary) }
            try manager.copyItem(at: source, to: binary)
        }
        // Owned by root with mode 755: launchd runs it as root, so no other user
        // may be able to replace it.
        try manager.setAttributes(
            [.ownerAccountID: 0, .groupOwnerAccountID: 0, .posixPermissions: 0o755],
            ofItemAtPath: binary.path)
        guard run("/usr/bin/codesign", ["-s", "-", "-f", binary.path]) == 0 else {
            throw CocoaError(.executableNotLoadable)
        }
        print("Binario instalado en \(Paths.binary)")

        if !manager.fileExists(atPath: Paths.config.path) {
            try Config.default.save(to: Paths.config)
            print("Configuración creada: tope 80%, piso 75%")
        }

        let plist = URL(fileURLWithPath: Paths.plist)
        try daemonPlist().write(to: plist, options: .atomic)
        try manager.setAttributes(
            [.ownerAccountID: 0, .groupOwnerAccountID: 0, .posixPermissions: 0o644],
            ofItemAtPath: plist.path)
        guard run("/bin/launchctl", ["bootstrap", "system", plist.path]) == 0 else {
            throw CocoaError(.executableLoad)
        }
        print("Servicio instalado y en marcha (\(Paths.label))")
    } catch {
        printError("tope: la instalación falló: \(error)")
        exit(1)
    }
}

/// Stops the daemon without uninstalling it. launchd starts it again with
/// `iniciar` or at the next boot. Leaves the adapter connected, no firmware
/// band and the system sleep enabled, as `rescate` does.
func stopDaemon() {
    if daemonLoaded() {
        // On SIGTERM the daemon itself writes `CHIE = 00` and removes the band.
        run("/bin/launchctl", ["bootout", "system/\(Paths.label)"])
        guard waitUntil(timeout: 10, { !daemonLoaded() }) else {
            printError("tope: el servicio no terminó de detenerse; vuelve a ejecutar «sudo tope detener»")
            exit(1)
        }
        print("Servicio detenido")
    } else {
        print("El servicio ya estaba detenido")
    }
    // Written again directly, in case the daemon could not do it.
    let smc = openSMC()
    let chie = CHIEControl(smc: smc)
    do {
        try chie.set(.connected)
    } catch {
        printError("tope: no se pudo escribir CHIE = 00: \(error)")
    }
    removeFirmwareBand(smc: smc)
    restoreSystemSleep()
    printCHIE(chie)
    print("Sin tope, la Mac carga hasta 100%. Vuelve con «sudo tope iniciar» o al reiniciar la Mac")
}

/// Starts the installed daemon again, for example after `detener`.
func startDaemon() {
    guard FileManager.default.fileExists(atPath: Paths.plist) else {
        printError("tope: el servicio no está instalado; instálalo con «sudo tope instalar»")
        exit(1)
    }
    if daemonLoaded() {
        print("El servicio ya estaba en marcha")
        return
    }
    guard run("/bin/launchctl", ["bootstrap", "system", Paths.plist]) == 0 else {
        printError("tope: launchd no pudo arrancar el servicio")
        exit(1)
    }
    print("Servicio en marcha (\(Paths.label))")
}

/// Removes the LaunchDaemon and the binary, leaving the adapter connected and
/// the system sleep enabled.
/// Keeps the configuration and the logs.
func uninstall() {
    if daemonLoaded() {
        // On SIGTERM the daemon itself writes `CHIE = 00`.
        run("/bin/launchctl", ["bootout", "system/\(Paths.label)"])
        print("Servicio detenido")
    }
    // Written again directly, in case the daemon could not do it.
    let smc = openSMC()
    let chie = CHIEControl(smc: smc)
    do {
        try chie.set(.connected)
    } catch {
        printError("tope: no se pudo escribir CHIE = 00: \(error)")
    }
    removeFirmwareBand(smc: smc)
    restoreSystemSleep()
    let native = PowerUILimit()
    if native.isSupported {
        do {
            try native.remove()
            print("Límite nativo quitado")
        } catch {
            printError("tope: no se pudo quitar el límite nativo: \(error)")
        }
    }
    for path in [Paths.plist, Paths.binary, Paths.calibration.path, Paths.discharge.path] where FileManager.default.fileExists(atPath: path) {
        do {
            try FileManager.default.removeItem(atPath: path)
            print("Borrado \(path)")
        } catch {
            printError("tope: no se pudo borrar \(path): \(error)")
        }
    }
    printCHIE(chie)
}

// MARK: - Daemon

/// Controller of the running daemon. Only touched from the main queue.
var daemonController: Controller?

/// Keeps the Mac awake on inactivity while a calibration runs.
let sleepAssertion = SleepAssertion()

/// Connection to the root power domain, needed to answer sleep notifications.
// `nonisolated(unsafe)`: the C power callback reads it, and it only runs on the
// main queue (the notification port is attached to `.main`).
nonisolated(unsafe) var rootPort: io_connect_t = 0

// The `kIOMessage*` constants are not imported into Swift ("cannot find
// 'kIOMessageSystemHasPoweredOn' in scope"), so their values are spelled out.
// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro).
let messageCanSystemSleep: natural_t = 0xE000_0270
let messageSystemWillSleep: natural_t = 0xE000_0280
let messageSystemHasPoweredOn: natural_t = 0xE000_0300

/// Receives the system power notifications on the main queue.
let powerCallback: IOServiceInterestCallback = { _, _, messageType, argument in
    switch messageType {
    case messageCanSystemSleep:
        IOAllowPowerChange(rootPort, Int(bitPattern: argument))
    case messageSystemWillSleep:
        // The tick runs before acknowledging: macOS waits up to 30 s for the
        // acknowledgement, and writing `CHIE` takes milliseconds.
        MainActor.assumeIsolated { daemonController?.tick(reason: .sleep) }
        IOAllowPowerChange(rootPort, Int(bitPattern: argument))
    case messageSystemHasPoweredOn:
        // Includes the short Power Nap wakes: logging them shows that they
        // reach the daemon.
        MainActor.assumeIsolated { daemonController?.tick(reason: .wake) }
    default:
        break
    }
}

// `kIOPMMessageClamshellStateChange` is not imported into Swift either:
// `iokit_family_msg(sub_iokit_powermanagement, 0x100)` = 0xE0000000 | (13 << 14) | 0x100.
// Verified on 2026-12-01 against IOKit/pwr_mgt/IOPM.h of macOS 26.
let messageClamshellStateChange: natural_t = 0xE003_4100

/// Runs a tick when the lid opens or closes (general interest of `IOPMrootDomain`).
let lidCallback: IOServiceInterestCallback = { _, _, messageType, _ in
    guard messageType == messageClamshellStateChange else { return }
    MainActor.assumeIsolated { daemonController?.tick() }
}

/// Runs a tick when the power source changes: charger plugged or unplugged,
/// adapter cut off or reconnected, or a new percentage.
let powerSourceCallback: IOPowerSourceCallbackType = { _ in
    MainActor.assumeIsolated { daemonController?.tick() }
}

/// Subscribes to the lid changes on the main queue.
///
/// - Returns: `false` if the subscription failed; the 60-second timer still runs.
@MainActor
func registerLidNotification() -> Bool {
    let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard rootDomain != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
    defer { IOObjectRelease(rootDomain) }
    IONotificationPortSetDispatchQueue(port, .main)
    var notification: io_object_t = 0
    return IOServiceAddInterestNotification(
        port, rootDomain, kIOGeneralInterest, lidCallback, nil, &notification) == KERN_SUCCESS
}

/// Subscribes to the power source changes on the main run loop.
///
/// - Returns: `false` if the subscription failed; the 60-second timer still runs.
@MainActor
func registerPowerSourceNotification() -> Bool {
    guard let source = IOPSNotificationCreateRunLoopSource(powerSourceCallback, nil)?
        .takeRetainedValue() else { return false }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    return true
}

/// Runs the control loop until a signal stops it.
///
/// Everything runs on the main queue: signals, timer and power notifications.
/// `CFRunLoopRun()` is used instead of `dispatchMain()` so the handlers run on
/// the main thread, where `MainActor.assumeIsolated` holds (pattern verified in
/// Swift 6 on 2026-11-30).
@MainActor
func runDaemon() -> Never {
    let log = FileLog(url: Paths.log)
    let (config, problem) = Config.load(from: Paths.config)
    if let problem { log.error(problem) }

    let smc: AppleSMC
    do {
        smc = try AppleSMC()
    } catch {
        // Without the SMC nothing can be done; launchd will retry.
        log.error("no se pudo abrir el SMC: \(error)")
        exit(1)
    }
    // A calibration saved before a daemon or Mac restart resumes from its phase,
    // after `start()` has written `CHIE = 00` as always.
    let controller = Controller(
        config: config, chie: CHIEControl(smc: smc), battery: IOPSBattery(),
        native: PowerUILimit(), logger: log,
        calibration: CalibrationState.load(from: Paths.calibration),
        closedLidEnabled: config.closedLid,
        saveCalibration: { state in
            guard let state else {
                CalibrationState.delete(at: Paths.calibration)
                return
            }
            do {
                try state.save(to: Paths.calibration)
            } catch {
                log.error("no se pudo guardar la calibración: \(error)")
            }
        },
        blockSleep: { sleepAssertion.set($0) },
        now: Date.init,
        environment: readEnvironment,
        sleep: PmsetSleep(),
        firmware: SMCFirmwareLimit(smc: smc),
        discharge: DischargeState.load(from: Paths.discharge),
        saveDischarge: { state in
            guard let state else {
                DischargeState.delete(at: Paths.discharge)
                return
            }
            do {
                try state.save(to: Paths.discharge)
            } catch {
                log.error("no se pudo guardar la descarga: \(error)")
            }
        })
    daemonController = controller
    controller.start()

    var signalSources: [DispatchSourceSignal] = []
    for number in [SIGTERM, SIGINT, SIGHUP] {
        // The default action is ignored so the dispatch source receives the signal.
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                daemonController?.stop()
                exit(0)
            }
        }
        source.resume()
        signalSources.append(source)
    }

    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now(), repeating: .seconds(60))
    timer.setEventHandler { MainActor.assumeIsolated { daemonController?.tick() } }
    timer.resume()

    // With the closed-lid mode enabled and the adapter cut off, neither
    // unplugging nor plugging in the charger sends a power-source notification:
    // for macOS the Mac already runs on battery (verified on 2026-12-01 on
    // macOS 26.7.3, M4 Pro). Polling every 2 s while `fastPoll` holds restores
    // the sleep within about 2 s of unplugging, instead of up to 60 s with the
    // lid closed and the Mac on battery. With the mode off there is no fast poll.
    var fastTimer: DispatchSourceTimer?
    if config.closedLid {
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2))
        source.setEventHandler {
            MainActor.assumeIsolated {
                guard let controller = daemonController, controller.fastPoll else { return }
                controller.tick()
            }
        }
        source.resume()
        fastTimer = source
    }

    var notifier: io_object_t = 0
    var port: IONotificationPortRef?
    rootPort = IORegisterForSystemPower(nil, &port, powerCallback, &notifier)
    if rootPort == 0 {
        log.error("no se pudo registrar el aviso de reposo; el ciclo sigue cada 60 s")
    } else {
        IONotificationPortSetDispatchQueue(port, .main)
    }
    // Power-source changes (charging, reconnecting) arrive here at once. With
    // the adapter cut off, plugging or unplugging the charger sends nothing;
    // the 2 s poll above covers that case in the closed-lid mode.
    if !registerPowerSourceNotification() {
        log.error("no se pudo registrar el aviso de cambio de energía; el ciclo sigue cada 60 s")
    }
    if !registerLidNotification() {
        log.error("no se pudo registrar el aviso de la tapa; el ciclo sigue cada 60 s")
    }

    CFRunLoopRun()
    // `CFRunLoopRun()` only returns if the run loop is stopped: leave the adapter connected.
    withExtendedLifetime((signalSources, timer, fastTimer)) {}
    controller.stop()
    exit(1)
}

// MARK: - Commands

let command: Command
do {
    command = try parseCommand(Array(CommandLine.arguments.dropFirst()))
} catch CommandError.unknown(let name) {
    printError("tope: comando desconocido «\(name)». Usa «tope ayuda» para ver los comandos")
    exit(1)
} catch CommandError.arguments(let detail) {
    printError("tope: \(detail)")
    exit(1)
}

// Writing to the SMC or to system files requires root.
if command.requiresRoot && geteuid() != 0 {
    printError("tope: este comando requiere sudo")
    exit(1)
}

switch command {
case .daemon:
    runDaemon()

case .status:
    printStatus()

case .set(let ceiling, let floor):
    saveLimits(ceiling: ceiling, floor: floor)

case .help:
    printHelp()

case .install:
    install()

case .uninstall:
    uninstall()

case .stop:
    stopDaemon()

case .start:
    startDaemon()

case .calibrate:
    startCalibration()

case .cancelCalibration:
    cancelCalibration()

case .closedLid(let enabled):
    saveClosedLid(enabled)

case .discharge(let target):
    startDischarge(target: target)

case .cancelDischarge:
    cancelDischarge()

case .diagnostic(let seconds):
    // The daemon and the diagnostic must not write `CHIE` at the same time.
    if daemonLoaded() {
        printError("tope: el servicio está cargado; detenlo antes con «sudo tope detener»")
        exit(1)
    }
    // While it runs, neither Ctrl-C nor closing the terminal can interrupt it:
    // there may be no daemon to reconnect, and an orphaned `08` would leave the
    // Mac without charging.
    signal(SIGINT, SIG_IGN)
    signal(SIGTERM, SIG_IGN)
    signal(SIGHUP, SIG_IGN)
    let chie = CHIEControl(smc: openSMC())
    let ok = runDiagnostic(
        chie: chie, battery: IOPSBattery(), hold: Double(seconds),
        wait: { Thread.sleep(forTimeInterval: $0) },
        print: { print($0) })
    print(ok ? "PUERTA: FUNCIONA" : "PUERTA: FALLA")
    printCHIE(chie)
    exit(ok ? 0 : 2)

case .rescue:
    // Without this, a running daemon would cut the adapter off again.
    DischargeState.delete(at: Paths.discharge)
    let smc = openSMC()
    let chie = CHIEControl(smc: smc)
    do {
        try chie.set(.connected)
    } catch {
        printError("tope: no se pudo reconectar: \(error)")
    }
    removeFirmwareBand(smc: smc)
    restoreSystemSleep()
    printCHIE(chie)
}
