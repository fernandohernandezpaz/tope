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
