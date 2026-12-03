// Tests for the controller with the firmware band method.

import Foundation
import Testing
@testable import TopeCore

/// Controller over a fake SMC that has the firmware keys.
final class FirmwareRig {
    let smc: FakeSMC
    let battery: FakeBattery
    let logger = FakeLogger()
    let sleep: FakeSMCSleepSpy
    var environmentReads = 0
    var sleepBlocked: [Bool] = []
    var controller: Controller!

    init(chie: UInt8 = 0x00, percentage: Int = 78, config: Config = .default,
         calibration: CalibrationState? = nil, closedLid: Bool = false) {
        smc = firmwareSMC(chie: chie)
        battery = FakeBattery(percentage: percentage)
        sleep = FakeSMCSleepSpy()
        controller = Controller(
            config: config, chie: CHIEControl(smc: smc), battery: battery,
            native: FakeNativeLimit(), logger: logger,
            calibration: calibration,
            closedLidEnabled: closedLid,
            blockSleep: { [unowned self] in self.sleepBlocked.append($0) },
            environment: { [unowned self] in
                self.environmentReads += 1
                return Environment(lidClosed: true, externalDisplay: true, physicalCharger: true)
            },
            sleep: sleep,
            firmware: SMCFirmwareLimit(smc: smc))
    }

    var band: FirmwareBand? { try? SMCFirmwareLimit(smc: smc).current() }
}

/// Sleep control that only counts the calls.
final class FakeSMCSleepSpy: SleepControl {
    var disables = 0
    var restores = 0
    func disable() throws { disables += 1 }
    func restore() throws { restores += 1 }
}

@Test func firmwareIsPreferredOverNativeAndChie() {
    let c = Config(ceiling: 80, floor: 75)
    #expect(chooseMethod(config: c, nativeSupported: true, firmwareSupported: true) == .firmware)
    #expect(chooseMethod(config: Config(ceiling: 60, floor: 55), nativeSupported: false,
                         firmwareSupported: true) == .firmware)
    #expect(chooseMethod(config: c, nativeSupported: true, firmwareSupported: false) == .native)
}

@Test func firmwareStartWrites00FirstThenTheBand() {
    let r = FirmwareRig(chie: 0x08)
    r.controller.start()
    #expect(r.smc.events.first == "CHIE=00")
    #expect(r.controller.method == .firmware)
    #expect(r.band == FirmwareBand(upper: 80, lower: 75))
    #expect(r.logger.infos.contains("método: firmware, banda 75-80%"))
}

@Test func firmwareTickNeverTouchesCHIE() {
    let r = FirmwareRig(percentage: 85)
    r.controller.start()
    let chieWrites = r.smc.writes.filter { $0.key == "CHIE" }.count
    r.controller.tick()
    r.controller.tick(reason: .sleep)
    #expect(r.smc.writes.filter { $0.key == "CHIE" }.count == chieWrites)
    #expect(r.smc.keys["CHIE"] == [0x00])
}

@Test func firmwareTickRestoresALostBand() {
    let r = FirmwareRig()
    r.controller.start()
    r.smc.keys["bfF0"] = [0]
    r.controller.tick()
    #expect(r.band == FirmwareBand(upper: 80, lower: 75))
    #expect(r.logger.infos.contains("firmware: banda restaurada"))
}

@Test func firmwareFailureFallsBackToChie() {
    let r = FirmwareRig()
    r.smc.ignoredKeys = ["bfD0"]
    r.controller.start()
    #expect(r.controller.method == .chie)
    #expect(r.smc.keys["bfF0"] == [0])
    #expect(!r.logger.errors.isEmpty)
}

@Test func firmwareTickFailingTwiceFallsBackToChie() {
    let r = FirmwareRig(percentage: 85)
    r.controller.start()
    r.smc.ignoredKeys = ["bfD0"]
    r.smc.keys["bfF0"] = [0]
    r.smc.keys["bfD0"] = [0, 0, 0, 0]
    r.controller.tick()
    #expect(r.controller.method == .firmware)
    r.controller.tick()
    #expect(r.controller.method == .chie)
    // Back on `CHIE`, the next cycle cuts off at 85% as usual.
    r.controller.tick()
    #expect(r.smc.keys["CHIE"] == [0x08])
}

@Test func firmwareStopRemovesTheBand() {
    let r = FirmwareRig()
    r.controller.start()
    r.controller.stop()
    #expect(r.band == nil)
    #expect(r.smc.keys["bfD0"] == [0, 0, 0, 0])
    #expect(r.smc.keys["CHIE"] == [0x00])
}

@Test func firmwareCalibrationRemovesTheBandAndUsesChie() {
    let r = FirmwareRig(percentage: 60,
                        calibration: CalibrationState(phase: .discharge, since: Date()))
    r.controller.start()
    #expect(r.controller.method == .chie)
    #expect(r.band == nil)
    r.controller.tick()
    #expect(r.smc.keys["CHIE"] == [0x08])
}

@Test func firmwareSkipsTheClosedLidRules() {
    let r = FirmwareRig(percentage: 85, closedLid: true)
    r.controller.start()
    r.controller.tick()
    #expect(r.environmentReads == 0)
    #expect(r.sleep.disables == 0)
    #expect(!r.controller.fastPoll)
}
