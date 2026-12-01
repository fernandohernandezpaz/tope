// Subcommands of `tope` and how they are parsed from the command line.
// Subcommand names and error messages are in Spanish: they are what the user sees.

/// A `tope` subcommand.
public enum Command: Equatable {
    /// Yes/no gate (`diagnostico`): cuts off, confirms the switch to battery and
    /// reconnects. `seconds` is how long the cut is held after confirming it.
    case diagnostic(seconds: Int)
    /// Emergency (`rescate`): only sets `CHIE = 00`.
    case rescue
}

/// Errors while parsing the arguments.
public enum CommandError: Error, Equatable {
    /// The subcommand does not exist.
    case unknown(String)
    /// The subcommand exists, but its arguments are not valid. Carries a message in Spanish.
    case arguments(String)
}

/// Maximum number of seconds `diagnostico` can hold the cut.
let maxDiagnosticSeconds = 120

/// Parses the command-line arguments.
///
/// - Parameter args: the arguments, without the program name.
/// - Returns: the requested subcommand.
/// - Throws: `CommandError.unknown` or `CommandError.arguments`.
public func parseCommand(_ args: [String]) throws -> Command {
    guard let name = args.first else { throw CommandError.unknown("") }
    let rest = Array(args.dropFirst())
    switch name {
    case "diagnostico":
        guard rest.count <= 1 else {
            throw CommandError.arguments("diagnostico acepta como mucho un número de segundos")
        }
        guard let text = rest.first else { return .diagnostic(seconds: 0) }
        guard let seconds = Int(text), (0...maxDiagnosticSeconds).contains(seconds) else {
            throw CommandError.arguments(
                "los segundos deben ser un entero de 0 a \(maxDiagnosticSeconds)")
        }
        return .diagnostic(seconds: seconds)
    case "rescate":
        guard rest.isEmpty else { throw CommandError.arguments("rescate no acepta argumentos") }
        return .rescue
    default:
        throw CommandError.unknown(name)
    }
}
