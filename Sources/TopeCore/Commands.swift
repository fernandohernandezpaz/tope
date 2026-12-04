// Subcommands of `tope`, how they are parsed from the command line, and system paths.
// Subcommand names and error messages are in Spanish: they are what the user sees.

import Foundation

/// A `tope` subcommand.
public enum Command: Equatable {
    /// Control loop (`servicio`); launchd runs it as root.
    case daemon
    /// Shows percentage, power source, `CHIE`, method and limits (`estado`).
    case status
    /// Saves the limits (`fijar <tope> [piso]`); `floor` is `nil` when omitted.
    case set(ceiling: Int, floor: Int?)
    /// Installs the binary and the LaunchDaemon (`instalar`).
    case install
    /// Removes the LaunchDaemon and the binary, leaving `CHIE = 00` and the system
    /// sleep enabled (`desinstalar`).
    case uninstall
    /// Stops the daemon until `iniciar` or the next boot (`detener`), leaving
    /// `CHIE = 00`, no firmware band and the system sleep enabled.
    case stop
    /// Starts the installed daemon again after `detener` (`iniciar`).
    case start
    /// Emergency (`rescate`): sets `CHIE = 00` and restores the system sleep.
    case rescue
    /// Yes/no gate (`diagnostico`): cuts off, confirms the switch to battery and
    /// reconnects. `seconds` is how long the cut is held after confirming it.
    case diagnostic(seconds: Int)
    /// Prints the list of subcommands (`ayuda`, or no arguments).
    case help
    /// Starts a calibration (`calibrar`): 15% → 100% → one hour → normal cycle.
    case calibrate
    /// Cancels the calibration in progress (`calibrar cancelar`).
    case cancelCalibration
    /// Enables or disables the optional closed-lid mode (`tapa activar|desactivar`).
    case closedLid(enabled: Bool)
    /// Forced discharge (`descargar [objetivo]`): cuts the adapter off until the
    /// battery drops to `target`; `nil` means the configured ceiling.
    case discharge(target: Int?)
    /// Cancels the forced discharge in progress (`descargar cancelar`).
    case cancelDischarge

    /// Whether the subcommand writes to the system and therefore requires root.
    ///
    /// Only `status` and `help` run without root: reading the SMC does not require it.
    public var requiresRoot: Bool {
        switch self {
        case .status, .help: false
        default: true
        }
    }
}

/// Errors while parsing the arguments.
public enum CommandError: Error, Equatable {
    /// The subcommand does not exist.
    case unknown(String)
    /// The subcommand exists, but its arguments are not valid. Carries a message in Spanish.
    case arguments(String)
}

/// System paths used by `tope`.
public enum Paths {
    /// Configuration file with ceiling and floor.
    public static let config = URL(fileURLWithPath: "/Library/Application Support/tope/config.json")
    /// Log of the daemon, rotated by `FileLog`.
    public static let log = URL(fileURLWithPath: "/Library/Logs/tope.log")
    /// Where launchd sends stdout and stderr. It is not `tope.log` because
    /// `FileLog` rotates that file while launchd keeps it open.
    public static let errorLog = "/Library/Logs/tope.stderr.log"
    /// Installed binary; `/usr/local/bin` belongs to `root:wheel` with mode 755.
    public static let binary = "/usr/local/bin/tope"
    /// LaunchDaemon property list.
    public static let plist = "/Library/LaunchDaemons/io.github.fernandohernandezpaz.tope.plist"
    /// launchd label of the daemon.
    public static let label = "io.github.fernandohernandezpaz.tope"
    /// State of the calibration in progress; it only exists while one runs.
    public static let calibration = URL(fileURLWithPath: "/Library/Application Support/tope/calibracion.json")
    /// State of the forced discharge in progress; it only exists while one runs.
    public static let discharge = URL(fileURLWithPath: "/Library/Application Support/tope/descarga.json")
}

/// Maximum number of seconds `diagnostico` can hold the cut.
let maxDiagnosticSeconds = 120

/// Parses the command-line arguments.
///
/// - Parameter args: the arguments, without the program name.
/// - Returns: the requested subcommand; with no arguments, `.help`.
/// - Throws: `CommandError.unknown` or `CommandError.arguments`.
public func parseCommand(_ args: [String]) throws -> Command {
    guard let name = args.first else { return .help }
    let rest = Array(args.dropFirst())

    /// Fails if the subcommand received arguments it does not take.
    func noArguments(_ command: Command) throws -> Command {
        guard rest.isEmpty else { throw CommandError.arguments("\(name) no acepta argumentos") }
        return command
    }

    switch name {
    // The English names (`daemon`, `status`, `set`, `install`, `uninstall`) are
    // hidden aliases: a LaunchDaemon installed by an older version still runs
    // `tope daemon`, and old habits keep working.
    case "servicio", "daemon": return try noArguments(.daemon)
    case "estado", "status": return try noArguments(.status)
    case "instalar", "install": return try noArguments(.install)
    case "desinstalar", "uninstall": return try noArguments(.uninstall)
    case "rescate": return try noArguments(.rescue)
    case "detener": return try noArguments(.stop)
    case "iniciar": return try noArguments(.start)
    case "ayuda": return try noArguments(.help)
    case "calibrar": return try parseCalibrate(rest)
    case "tapa": return try parseClosedLid(rest)
    case "fijar", "set": return try parseSet(rest)
    case "descargar": return try parseDischarge(rest)
    case "diagnostico": return try parseDiagnostic(rest)
    default: throw CommandError.unknown(name)
    }
}

/// Parses `set <tope> [piso]` and validates it with `Config.make`.
private func parseSet(_ rest: [String]) throws -> Command {
    guard (1...2).contains(rest.count) else {
        throw CommandError.arguments("uso: tope fijar <tope> [piso]")
    }
    guard let ceiling = Int(rest[0]) else {
        throw CommandError.arguments("el tope debe ser un número entero")
    }
    var floor: Int?
    if rest.count == 2 {
        guard let value = Int(rest[1]) else {
            throw CommandError.arguments("el piso debe ser un número entero")
        }
        floor = value
    }
    do {
        _ = try Config.make(ceiling: ceiling, floor: floor)
    } catch ConfigError.ceilingOutOfRange {
        throw CommandError.arguments("el tope debe estar entre 50 y 100")
    } catch {
        throw CommandError.arguments("el piso debe estar entre 20 y el tope menos 1")
    }
    return .set(ceiling: ceiling, floor: floor)
}

/// Parses `calibrar` and `calibrar cancelar`.
private func parseCalibrate(_ rest: [String]) throws -> Command {
    switch rest {
    case []: return .calibrate
    case ["cancelar"]: return .cancelCalibration
    default: throw CommandError.arguments("uso: tope calibrar [cancelar]")
    }
}

/// Parses `tapa activar` and `tapa desactivar`.
private func parseClosedLid(_ rest: [String]) throws -> Command {
    switch rest {
    case ["activar"]: return .closedLid(enabled: true)
    case ["desactivar"]: return .closedLid(enabled: false)
    default: throw CommandError.arguments("uso: tope tapa activar|desactivar")
    }
}

/// Parses `diagnostico [segundos]`.
private func parseDiagnostic(_ rest: [String]) throws -> Command {
    guard rest.count <= 1 else {
        throw CommandError.arguments("diagnostico acepta como mucho un número de segundos")
    }
    guard let text = rest.first else { return .diagnostic(seconds: 0) }
    guard let seconds = Int(text), (0...maxDiagnosticSeconds).contains(seconds) else {
        throw CommandError.arguments(
            "los segundos deben ser un entero de 0 a \(maxDiagnosticSeconds)")
    }
    return .diagnostic(seconds: seconds)
}

/// Parses `descargar`, `descargar <objetivo>` and `descargar cancelar`.
private func parseDischarge(_ rest: [String]) throws -> Command {
    switch rest {
    case []: return .discharge(target: nil)
    case ["cancelar"]: return .cancelDischarge
    case let args where args.count == 1:
        let range = DischargeState.minimumTarget...DischargeState.maximumTarget
        guard let target = Int(args[0]), range.contains(target) else {
            throw CommandError.arguments(
                "el objetivo debe ser un entero de \(range.lowerBound) a \(range.upperBound)")
        }
        return .discharge(target: target)
    default: throw CommandError.arguments("uso: tope descargar [objetivo|cancelar]")
    }
}
