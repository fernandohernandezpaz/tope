// Tests for the subcommand parser.

import Testing
@testable import TopeCore

@Test func parseDiagnostic() throws {
    #expect(try parseCommand(["diagnostico"]) == .diagnostic(seconds: 0))
    #expect(try parseCommand(["diagnostico", "30"]) == .diagnostic(seconds: 30))
    #expect(throws: CommandError.self) { try parseCommand(["diagnostico", "500"]) }
    #expect(throws: CommandError.self) { try parseCommand(["diagnostico", "x"]) }
    #expect(try parseCommand(["rescate"]) == .rescue)
}

@Test func parseStop() throws {
    #expect(try parseCommand(["detener"]) == .stop)
    #expect(throws: CommandError.self) { try parseCommand(["detener", "ya"]) }
}

@Test func parseStart() throws {
    #expect(try parseCommand(["iniciar"]) == .start)
    #expect(throws: CommandError.self) { try parseCommand(["iniciar", "ya"]) }
}

@Test func parseSet() throws {
    #expect(try parseCommand(["set", "85"]) == .set(ceiling: 85, floor: nil))
    #expect(try parseCommand(["set", "85", "78"]) == .set(ceiling: 85, floor: 78))
}

@Test func parseSetRejectsHigherFloor() {
    #expect(throws: CommandError.self) { try parseCommand(["set", "80", "90"]) }
}

@Test func parseSetRejectsText() {
    #expect(throws: CommandError.self) { try parseCommand(["set", "abc"]) }
}

@Test func parseEmptyIsHelp() throws {
    #expect(try parseCommand([]) == .help)
    #expect(try parseCommand(["ayuda"]) == .help)
}

@Test func parseUnknown() {
    #expect(throws: CommandError.unknown("volar")) { try parseCommand(["volar"]) }
}

@Test func onlyStatusAndHelpRunWithoutRoot() throws {
    let all: [Command] = [.daemon, .status, .set(ceiling: 80, floor: nil), .install,
                          .uninstall, .stop, .start, .rescue, .diagnostic(seconds: 0), .help,
                          .closedLid(enabled: true)]
    #expect(all.filter { !$0.requiresRoot } == [.status, .help])
    #expect(try parseCommand(["daemon"]) == .daemon)
    #expect(try parseCommand(["status"]) == .status)
    #expect(try parseCommand(["install"]) == .install)
    #expect(try parseCommand(["uninstall"]) == .uninstall)
}

@Test func parseCalibrate() throws {
    #expect(try parseCommand(["calibrar"]) == .calibrate)
    #expect(try parseCommand(["calibrar", "cancelar"]) == .cancelCalibration)
    #expect(throws: CommandError.self) { try parseCommand(["calibrar", "x"]) }
    #expect(Command.calibrate.requiresRoot && Command.cancelCalibration.requiresRoot)
}

@Test func parseClosedLid() throws {
    #expect(try parseCommand(["tapa", "activar"]) == .closedLid(enabled: true))
    #expect(try parseCommand(["tapa", "desactivar"]) == .closedLid(enabled: false))
    #expect(throws: CommandError.arguments("uso: tope tapa activar|desactivar")) { try parseCommand(["tapa"]) }
    #expect(throws: CommandError.arguments("uso: tope tapa activar|desactivar")) { try parseCommand(["tapa", "x"]) }
}
