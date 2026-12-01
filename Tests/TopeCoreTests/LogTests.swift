// Tests for the log file: line format and rotation.

import Foundation
import Testing
@testable import TopeCore

@Test func writesLineWithLevel() throws {
    let url = try temporaryDirectory().appendingPathComponent("tope.log")
    let log = FileLog(url: url, now: { Date(timeIntervalSince1970: 1_796_000_000) })
    log.info("arranque")
    log.error("falla")
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 2)
    let pattern = #/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}([+-]\d{2}:\d{2}|Z) \[(INFO|ERROR)\] .+$/#
    #expect(lines.allSatisfy { $0.wholeMatch(of: pattern) != nil })
    #expect(lines[0].hasSuffix("[INFO] arranque"))
    #expect(lines[1].hasSuffix("[ERROR] falla"))
}
