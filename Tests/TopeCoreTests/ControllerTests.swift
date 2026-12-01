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

/// Controller with a calibration in progress, a fake clock and recorders for
/// what it saves and for the sleep assertion.
final class CalibrationRig {
    let smc: FakeSMC
    let battery: FakeBattery
    let logger = FakeLogger()
    var saved: [CalibrationState?] = []
    var sleepBlocked: [Bool] = []
    var now = t0
    var controller: Controller!

    init(phase: CalibrationPhase, chie: UInt8, percentage: Int) {
        smc = FakeSMC(keys: ["CHIE": [chie]])
        battery = FakeBattery(percentage: percentage)
        controller = Controller(
            config: .default, chie: CHIEControl(smc: smc), battery: battery,
            native: FakeNativeLimit(), logger: logger,
            calibration: CalibrationState(phase: phase, since: t0),
            saveCalibration: { [unowned self] in self.saved.append($0) },
            blockSleep: { [unowned self] in self.sleepBlocked.append($0) },
            now: { [unowned self] in self.now })
    }
}

@Test func calibrationDischargeCutsOffAndBlocksSleep() {
    let r = CalibrationRig(phase: .discharge, chie: 0x00, percentage: 60)
    r.controller.start()
    r.controller.tick()
    #expect(r.smc.writes.map(\.bytes) == [[0x00], [0x08]])
    #expect(r.sleepBlocked == [true])
}

@Test func calibrationIgnoresFloorWhileDischarging() {
    let r = CalibrationRig(phase: .discharge, chie: 0x08, percentage: 70)
    r.controller.tick()
    #expect(r.smc.writes.isEmpty)
}

@Test func calibrationCompleteReturnsToCycle() {
    let r = CalibrationRig(phase: .discharge, chie: 0x08, percentage: 15)
    r.controller.tick()
    #expect(r.smc.keys["CHIE"] == [0x00])
    #expect(r.controller.calibration?.phase == .charge)

    r.battery.percentage = 100
    r.now = t0.addingTimeInterval(7200)
    r.controller.tick()
    #expect(r.controller.calibration == CalibrationState(phase: .hold, since: r.now))

    r.now = r.now.addingTimeInterval(3600)
    r.controller.tick()
    #expect(r.controller.calibration == nil)
    #expect(r.saved.last! == nil)
    #expect(r.sleepBlocked.last == false)
    #expect(r.smc.keys["CHIE"] == [0x08])
    #expect(r.logger.infos.contains("calibración terminada"))
}

/// Controller with an injectable environment and a fake sleep control.
final class ClosedLidRig {
    let smc: FakeSMC
    let battery: FakeBattery
    let logger = FakeLogger()
    var environment = Environment(lidClosed: true, externalDisplay: true, physicalCharger: true)
    var controller: Controller!

    init(chie: UInt8, percentage: Int) {
        smc = FakeSMC(keys: ["CHIE": [chie]])
        battery = FakeBattery(percentage: percentage)
        controller = Controller(
            config: .default, chie: CHIEControl(smc: smc), battery: battery,
            native: FakeNativeLimit(), logger: logger,
            environment: { [unowned self] in self.environment },
            sleep: FakeSleep(smc: smc))
    }
}

@Test func cutWithLidClosedDisablesSleepFirst() {
    let r = ClosedLidRig(chie: 0x00, percentage: 80)
    r.controller.tick()
    #expect(r.smc.events == ["disable", "CHIE=08"])
}

@Test func reconnectWithLidClosedRestoresAfter() {
    let r = ClosedLidRig(chie: 0x08, percentage: 75)
    r.controller.tick()
    #expect(r.smc.events == ["CHIE=00", "restore"])
}

@Test func leavingModeRestoresSleep() {
    let r = ClosedLidRig(chie: 0x00, percentage: 80)
    r.controller.tick()
    r.environment = Environment(lidClosed: true, externalDisplay: true, physicalCharger: false)
    r.controller.tick()
    #expect(r.smc.events == ["disable", "CHIE=08", "restore"])
}

@Test func enteringWithAdapterCutReconnectsFirst() {
    let r = ClosedLidRig(chie: 0x08, percentage: 85)
    r.controller.tick()
    #expect(r.smc.events == ["CHIE=00", "restore", "disable", "CHIE=08"])
    #expect(r.logger.infos.contains("tapa cerrada: se reconecta"))
}

@Test func startAndStopRestoreSleep() {
    let r = ClosedLidRig(chie: 0x00, percentage: 78)
    r.controller.start()
    #expect(Array(r.smc.events.prefix(2)) == ["CHIE=00", "restore"])
    r.smc.events = []
    r.controller.stop()
    #expect(r.smc.events == ["CHIE=00", "restore"])
}

@Test func sleepInClosedLidModeDoesNotCutByTolerance() {
    let r = ClosedLidRig(chie: 0x00, percentage: 74)
    r.controller.tick(reason: .sleep)
    #expect(r.smc.writes.isEmpty)
}
