// Tests for CHIEControl: writing, reading back and interpreting `CHIE`.

import Testing
@testable import TopeCore

@Test func setCutOffWrites08() throws {
    let smc = FakeSMC()
    try CHIEControl(smc: smc).set(.cutOff)
    #expect(smc.writes.map(\.bytes) == [[0x08]])
    #expect(smc.writes.map(\.key) == ["CHIE"])
}

@Test func setConnectedWrites00() throws {
    let smc = FakeSMC(keys: ["CHIE": [0x08]])
    try CHIEControl(smc: smc).set(.connected)
    #expect(smc.writes.map(\.bytes) == [[0x00]])
}

@Test func setDetectsNotApplied() {
    let smc = FakeSMC()
    smc.ignoreWrites = true
    #expect(throws: CHIEControlError.notApplied(requested: .cutOff, read: [0x00])) {
        try CHIEControl(smc: smc).set(.cutOff)
    }
}

@Test func readInterprets00And08() throws {
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x00]])).read() == .connected)
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x08]])).read() == .cutOff)
}

@Test func readEmptyThrows() {
    #expect(throws: SMCError.wrongSize(expected: 1, received: 0)) {
        try CHIEControl(smc: FakeSMC(keys: ["CHIE": []])).read()
    }
}
