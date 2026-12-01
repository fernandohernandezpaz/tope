// Tests for the configuration: validation of ceiling and floor, load and save.

import Foundation
import Testing
@testable import TopeCore

@Test func makeWithoutFloorUsesCeilingMinus5() throws {
    #expect(try Config.make(ceiling: 85, floor: nil) == Config(ceiling: 85, floor: 80))
}

@Test func makeRejectsCeilingOutOfRange() {
    #expect(throws: ConfigError.ceilingOutOfRange(49)) { try Config.make(ceiling: 49, floor: nil) }
    #expect(throws: ConfigError.ceilingOutOfRange(101)) { try Config.make(ceiling: 101, floor: nil) }
}

@Test func makeRejectsFloorNotBelowCeiling() {
    #expect(throws: ConfigError.invalidFloor(floor: 80, ceiling: 80)) {
        try Config.make(ceiling: 80, floor: 80)
    }
}

@Test func makeRejectsFloorBelow20() {
    #expect(throws: ConfigError.invalidFloor(floor: 10, ceiling: 80)) {
        try Config.make(ceiling: 80, floor: 10)
    }
}

/// Creates an empty temporary directory for one test.
func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("tope-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func saveAndLoadRoundTrip() throws {
    let url = try temporaryDirectory().appendingPathComponent("sub/config.json")
    try Config(ceiling: 90, floor: 85).save(to: url)
    let loaded = Config.load(from: url)
    #expect(loaded.config == Config(ceiling: 90, floor: 85))
    #expect(loaded.problem == nil)
    let json = try String(contentsOf: url, encoding: .utf8)
    #expect(json.contains("\"tope\"") && json.contains("\"piso\""))
}

@Test func loadMissingFileUsesDefault() throws {
    let loaded = Config.load(from: try temporaryDirectory().appendingPathComponent("no.json"))
    #expect(loaded.config == .default)
    #expect(loaded.problem != nil)
}

/// Review focus 1: a corrupt or out-of-range `config.json` must fall back to 80/75.
@Test func loadInvalidConfigUsesDefault() throws {
    let url = try temporaryDirectory().appendingPathComponent("config.json")
    for content in ["{basura", #"{"tope":120,"piso":75}"#] {
        try content.write(to: url, atomically: true, encoding: .utf8)
        let loaded = Config.load(from: url)
        #expect(loaded.config == .default)
        #expect(loaded.problem != nil)
    }
}
