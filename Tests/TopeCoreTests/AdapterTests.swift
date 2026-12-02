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

@Test func readUsesOnlyTheCutOffBit() throws {
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x10]])).read() == .connected)
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x18]])).read() == .cutOff)
}

/// The SMC turns on bit `0x10` by itself shortly after the charger is plugged in.
@Test func setConnectedAcceptsExtraBits() throws {
    let smc = FakeSMC(keys: ["CHIE": [0x08]])
    smc.extraReadBits = 0x10
    try CHIEControl(smc: smc).set(.connected)
}

@Test func setCutOffWithoutCutBitThrows() {
    let smc = FakeSMC(keys: ["CHIE": [0x10]])
    smc.ignoreWrites = true
    #expect(throws: CHIEControlError.notApplied(requested: .cutOff, read: [0x10])) {
        try CHIEControl(smc: smc).set(.cutOff)
    }
}
