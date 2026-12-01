// Tests for the daemon controller, with a fake SMC, battery, native limit and logger.

import Testing
@testable import TopeCore

/// Pieces of a controller under test.
struct Rig {
    let smc: FakeSMC
    let battery: FakeBattery
    let native: FakeNativeLimit
    let logger: FakeLogger
    let controller: Controller
}

/// Builds a controller with the given `CHIE`, percentage and configuration.
func rig(chie: UInt8 = 0x00, percentage: Int = 78, config: Config = .default,
         nativeSupported: Bool = false) -> Rig {
    let smc = FakeSMC(keys: ["CHIE": [chie]])
    let battery = FakeBattery(percentage: percentage)
    let native = FakeNativeLimit(isSupported: nativeSupported)
    let logger = FakeLogger()
    let controller = Controller(
        config: config, chie: CHIEControl(smc: smc), battery: battery,
        native: native, logger: logger)
    return Rig(smc: smc, battery: battery, native: native, logger: logger, controller: controller)
}

@Test func startWrites00First() {
    let r = rig(chie: 0x08)
    r.controller.start()
    #expect(r.smc.writes.first?.bytes == [0x00])
    #expect(r.logger.all.contains { $0.contains("08") })
}

@Test func stopWrites00() {
    let r = rig(chie: 0x08)
    r.controller.stop()
    #expect(r.smc.writes.map(\.bytes) == [[0x00]])
    #expect(r.smc.keys["CHIE"] == [0x00])
}
