// Tests for the firmware charge band (bfD0, bfE0, bfF0), with a fake SMC.

import Testing
@testable import TopeCore

/// A fake SMC with the three firmware keys at zero, like this Mac on 2026-12-02.
func firmwareSMC(chie: UInt8 = 0x00) -> FakeSMC {
    FakeSMC(keys: ["CHIE": [chie], "bfD0": [0, 0, 0, 0], "bfE0": [0, 0, 0, 0], "bfF0": [0]])
}

@Test func firmwareSupportedNeedsTheThreeKeys() {
    #expect(SMCFirmwareLimit(smc: firmwareSMC()).isSupported)
    #expect(!SMCFirmwareLimit(smc: FakeSMC()).isSupported)
    let wrongSize = firmwareSMC()
    wrongSize.keys["bfD0"] = [0]
    #expect(!SMCFirmwareLimit(smc: wrongSize).isSupported)
}

@Test func firmwareSetWritesInOrderLittleEndian() throws {
    let smc = firmwareSMC()
    try SMCFirmwareLimit(smc: smc).set(upper: 80, lower: 75)
    #expect(smc.events == ["bfF0=00", "bfD0=50000000", "bfE0=4b000000", "bfF0=02"])
}

@Test func firmwareCurrentReadsTheActiveBand() throws {
    let smc = firmwareSMC()
    let limit = SMCFirmwareLimit(smc: smc)
    #expect(try limit.current() == nil)
    try limit.set(upper: 80, lower: 79)
    #expect(try limit.current() == FirmwareBand(upper: 80, lower: 79))
}

@Test func firmwareSetNotReflectedDeactivatesAndThrows() {
    let smc = firmwareSMC()
    smc.ignoreWrites = true
    #expect(throws: FirmwareLimitError.self) {
        try SMCFirmwareLimit(smc: smc).set(upper: 80, lower: 75)
    }
    // The last write turns the band off, so a failure never leaves it half set.
    #expect(smc.events.last == "bfF0=00")
}

@Test func firmwareRemoveClearsTheThreeKeys() throws {
    let smc = firmwareSMC()
    let limit = SMCFirmwareLimit(smc: smc)
    try limit.set(upper: 80, lower: 75)
    try limit.remove()
    #expect(smc.keys["bfF0"] == [0])
    #expect(smc.keys["bfD0"] == [0, 0, 0, 0])
    #expect(smc.keys["bfE0"] == [0, 0, 0, 0])
    #expect(try limit.current() == nil)
}
