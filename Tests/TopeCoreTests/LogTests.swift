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

@Test func rotatesAboveMax() throws {
    let url = try temporaryDirectory().appendingPathComponent("tope.log")
    let log = FileLog(url: url, maxBytes: 100)
    for i in 1...5 { log.info("línea número \(i) de la prueba") }
    let rotated = URL(fileURLWithPath: url.path + ".1")
    #expect(FileManager.default.fileExists(atPath: rotated.path))
    let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? .max
    #expect(size <= 100)
    #expect(try String(contentsOf: url, encoding: .utf8).contains("línea número 5"))
}
