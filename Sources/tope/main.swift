// Entry point of `tope`: parses the arguments and wires up the real implementations.
// Everything printed is in Spanish: it is what the user sees.

import Darwin
import Foundation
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

let command: Command
do {
    command = try parseCommand(Array(CommandLine.arguments.dropFirst()))
} catch CommandError.unknown(let name) {
    printError("tope: comando desconocido «\(name)». Comandos: diagnostico [segundos], rescate")
    exit(1)
} catch CommandError.arguments(let detail) {
    printError("tope: \(detail)")
    exit(1)
}

// Both commands write to the SMC, and writing requires root.
guard geteuid() == 0 else {
    printError("tope: este comando requiere sudo")
    exit(1)
}

switch command {
case .diagnostic(let seconds):
    // While it runs, neither Ctrl-C nor closing the terminal can interrupt it:
    // there is no daemon yet to reconnect, and an orphaned `08` would leave the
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
