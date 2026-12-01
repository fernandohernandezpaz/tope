// Entry point of `tope`: parses the arguments and wires up the real implementations.
// Everything printed is in Spanish: it is what the user sees.

import Darwin
import Foundation
import IOKit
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
        print("Fuente: \(reading.onBattery ? "batería" : "corriente (AC)")")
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
    let method = chooseMethod(config: config, nativeSupported: PowerUILimit().isSupported)
    print("Método: \(method == .native ? "nativo" : "chie")")
    print("Tope: \(config.ceiling)%, piso: \(config.floor)%"
          + (problem == nil ? "" : " (valores por defecto: no hay un config.json válido)"))
    print("Daemon: \(daemonLoaded() ? "cargado" : "no cargado")")
}

/// Saves the limits and restarts the daemon if it is loaded.
func saveLimits(ceiling: Int, floor: Int?) {
    do {
        let config = try Config.make(ceiling: ceiling, floor: floor)
        try config.save(to: Paths.config)
        print("Guardado: tope \(config.ceiling)%, piso \(config.floor)%")
        if daemonLoaded() {
            restartDaemon()
            print("Daemon reiniciado con la configuración nueva")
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
      tope status                   muestra batería, CHIE, método y límites
      sudo tope set <tope> [piso]   guarda los límites (tope 50–100, piso 20–tope−1;
                                    por defecto, piso = tope − 5)
      sudo tope install             instala el binario y el daemon
      sudo tope uninstall           quita el daemon y deja el adaptador conectado
      sudo tope rescate             emergencia: deja el adaptador conectado (CHIE = 00)
      sudo tope diagnostico [s]     corta y reconecta el adaptador para probarlo;
                                    mantiene el corte s segundos (0–120)
      tope daemon                   bucle de control (lo lanza launchd)
      tope ayuda                    muestra esta ayuda
    """)
}

// MARK: - Daemon

/// Controller of the running daemon. Only touched from the main queue.
var daemonController: Controller?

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
    let controller = Controller(
        config: config, chie: CHIEControl(smc: smc), battery: IOPSBattery(),
        native: PowerUILimit(), logger: log)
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

    var notifier: io_object_t = 0
    var port: IONotificationPortRef?
    rootPort = IORegisterForSystemPower(nil, &port, powerCallback, &notifier)
    if rootPort == 0 {
        log.error("no se pudo registrar el aviso de reposo; el ciclo sigue cada 60 s")
    } else {
        IONotificationPortSetDispatchQueue(port, .main)
    }

    CFRunLoopRun()
    // `CFRunLoopRun()` only returns if the run loop is stopped: leave the adapter connected.
    withExtendedLifetime((signalSources, timer)) {}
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

case .diagnostic(let seconds):
    // The daemon and the diagnostic must not write `CHIE` at the same time.
    if daemonLoaded() {
        printError("tope: el daemon está cargado; detenlo antes con "
                   + "«sudo launchctl bootout system/\(Paths.label)»")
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
    print(ok ? "PUERTA: OK" : "PUERTA: FALLA")
    printCHIE(chie)
    exit(ok ? 0 : 2)

case .rescue:
    let chie = CHIEControl(smc: openSMC())
    do {
        try chie.set(.connected)
    } catch {
        printError("tope: no se pudo reconectar: \(error)")
    }
    printCHIE(chie)

default:
    printError("tope: comando todavía no implementado")
    exit(1)
}
