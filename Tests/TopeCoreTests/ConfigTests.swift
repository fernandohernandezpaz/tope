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
