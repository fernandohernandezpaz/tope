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

@Test func tickCutsAtCeilingAndReconnectsAtFloor() {
    let r = rig(chie: 0x00, percentage: 80)
    r.controller.tick()
    #expect(r.smc.writes.map(\.bytes) == [[0x08]])
    r.battery.percentage = 77
    r.controller.tick()
    #expect(r.smc.writes.count == 1)
    r.battery.percentage = 75
    r.controller.tick()
    #expect(r.smc.writes.map(\.bytes) == [[0x08], [0x00]])
}

/// Review focus 2: unplugged while cut off and plugged back in below the floor → reconnect.
@Test func reconnectsBelowFloorAfterUnplug() {
    let r = rig(chie: 0x08, percentage: 70)
    r.controller.tick()
    #expect(r.smc.writes.map(\.bytes) == [[0x00]])
}

/// Review focus 3: a failure in the middle of the tick must not leave an orphaned `08`.
@Test func smcErrorLeavesConnected() {
    let r = rig(chie: 0x08, percentage: 85)
    r.battery.failFromRead = 1
    r.controller.tick()
    #expect(r.smc.writes.last?.bytes == [0x00])
    #expect(!r.logger.errors.isEmpty)
}

@Test func nativeSupportedDoesNotTouchCHIEInTick() {
    let r = rig(chie: 0x00, percentage: 85, nativeSupported: true)
    r.controller.start()
    #expect(r.controller.method == .native)
    #expect(r.native.limit == 80)
    let writesAfterStart = r.smc.writes.count
    r.controller.tick()
    #expect(r.smc.writes.count == writesAfterStart)
}

@Test func nativeFailureFallsBackToChie() {
    let r = rig(nativeSupported: true)
    r.native.setError = FakeError()
    r.controller.start()
    #expect(r.controller.method == .chie)
    #expect(!r.logger.errors.isEmpty)
}

@Test func tickWithReasonLogsState() {
    let r = rig(chie: 0x00, percentage: 78)
    r.controller.tick(reason: .wake)
    #expect(r.logger.infos.contains("despertar: 78%, conectado"))
    #expect(r.smc.writes.isEmpty)
}

@Test func sleepCutsOffByTolerance() {
    let r = rig(chie: 0x00, percentage: 74)
    r.controller.tick(reason: .sleep)
    #expect(r.smc.writes.map(\.bytes) == [[0x08]])
    #expect(r.logger.infos.contains("dormir: cortado a 74% (tolerancia)"))

    let low = rig(chie: 0x00, percentage: 71)
    low.controller.tick(reason: .sleep)
    #expect(low.smc.writes.isEmpty)
}

@Test func hardFloorReconnectsAt10() {
    let r = rig(chie: 0x08, percentage: 10, config: Config(ceiling: 80, floor: 75))
    r.controller.tick()
    #expect(r.smc.writes.map(\.bytes) == [[0x00]])
    #expect(r.logger.infos.contains { $0.contains("suelo") })
}
