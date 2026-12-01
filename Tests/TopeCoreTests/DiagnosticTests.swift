// Tests for the yes/no gate: cut off, confirm the switch to battery, reconnect.

import Testing
@testable import TopeCore

/// Runs the diagnostic with no real waits and no output, on the given SMC and battery.
private func diagnose(
    _ smc: FakeSMC, _ battery: FakeBattery, hold: Double = 0,
    wait: (Double) -> Void = { _ in }
) -> Bool {
    runDiagnostic(
        chie: CHIEControl(smc: smc), battery: battery, hold: hold,
        wait: wait, print: { _ in })
}

@Test func diagnosticOKWithTransitions() {
    let smc = FakeSMC()
    #expect(diagnose(smc, FakeBattery(smc: smc)))
    #expect(smc.writes.last?.bytes == [0x00])
}

@Test func diagnosticFailsIfNoSwitchToBattery() {
    let smc = FakeSMC()
    #expect(!diagnose(smc, FakeBattery(onBattery: false)))
    #expect(smc.writes.last?.bytes == [0x00])
}

/// Review focus 5: a failure with the adapter cut off must end at `00`.
@Test func diagnosticErrorLeavesConnected() {
    let smc = FakeSMC()
    let battery = FakeBattery(smc: smc)
    battery.failFromRead = 2  // reading 1 is the initial one; reading 2 is already cut off
    #expect(!diagnose(smc, battery))
    #expect(smc.writes.map(\.bytes).contains([0x08]))
    #expect(smc.writes.last?.bytes == [0x00])
}

@Test func diagnosticWithoutChargerDoesNotTouchCHIE() {
    let smc = FakeSMC()
    #expect(!diagnose(smc, FakeBattery(onBattery: true)))
    #expect(smc.writes.isEmpty)
}

@Test func diagnosticHoldsTheCut() {
    let smc = FakeSMC()
    var waitedWhileCut = 0.0
    let ok = diagnose(smc, FakeBattery(smc: smc), hold: 30) { seconds in
        if smc.keys["CHIE"] == [0x08] { waitedWhileCut += seconds }
    }
    #expect(ok)
    #expect(waitedWhileCut >= 30)
}
