// Tests for the forced discharge (`tope descargar`).

import Foundation
import Testing
@testable import TopeCore

/// Controller with the firmware band and a forced discharge to `target`.
final class DischargeRig {
    let smc: FakeSMC
    let battery: FakeBattery
    let logger = FakeLogger()
    var saved: [DischargeState?] = []
    var controller: Controller!

    init(percentage: Int, target: Int = 80, firmware: Bool = true) {
        smc = firmware ? firmwareSMC(chie: 0x00) : FakeSMC(keys: ["CHIE": [0x00]])
        battery = FakeBattery(percentage: percentage)
        controller = Controller(
            config: .default, chie: CHIEControl(smc: smc), battery: battery,
            native: FakeNativeLimit(), logger: logger,
            firmware: firmware ? SMCFirmwareLimit(smc: smc) : nil,
            discharge: DischargeState(target: target),
            saveDischarge: { [unowned self] in self.saved.append($0) })
    }

    var chie: [UInt8]? { smc.keys["CHIE"] }
}

/// The reported case: firmware band at 80%, battery at 83% and charger connected.
@Test func dischargeCutsOffWithFirmwareAndReconnectsAtTarget() {
    let r = DischargeRig(percentage: 83)
    r.controller.start()
    #expect(r.controller.method == .firmware)
    r.controller.tick()
    #expect(r.chie == [0x08])
    r.battery.percentage = 81
    r.controller.tick()
    #expect(r.chie == [0x08])
    r.battery.percentage = 80
    r.controller.tick()
    #expect(r.chie == [0x00])
    #expect(r.controller.discharge == nil)
    #expect(r.saved == [nil])
    // Back to the normal cycle: it stays connected.
    r.battery.percentage = 79
    r.controller.tick()
    #expect(r.chie == [0x00])
}

@Test func dischargeReconnectsBeforeSleepAndCutsOffOnWake() {
    let r = DischargeRig(percentage: 85)
    r.controller.start()
    r.controller.tick()
    #expect(r.chie == [0x08])
    r.controller.tick(reason: .sleep)
    #expect(r.chie == [0x00])
    r.controller.tick(reason: .wake)
    #expect(r.chie == [0x08])
}

@Test func dischargeAlreadyAtTargetEndsWithoutCutting() {
    let r = DischargeRig(percentage: 78, firmware: false)
    r.controller.start()
    r.controller.tick()
    #expect(!r.smc.writes.contains { $0.bytes == [0x08] })
    #expect(r.controller.discharge == nil)
}

@Test func dischargeReconnectsAfterReadError() {
    let r = DischargeRig(percentage: 90, firmware: false)
    r.controller.start()
    r.controller.tick()
    #expect(r.chie == [0x08])
    r.battery.failFromRead = r.battery.reads + 1
    r.controller.tick()
    #expect(r.chie == [0x00])
}

@Test func dischargeEndsAtHardFloor() {
    #expect(DischargeState(target: 20).finished(percentage: 10))
    #expect(!DischargeState(target: 80).finished(percentage: 81))
}

@Test func dischargeStateRoundTripsInSpanish() throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathComponent("descarga.json")
    try DischargeState(target: 80).save(to: url)
    #expect(String(decoding: try Data(contentsOf: url), as: UTF8.self) == #"{"objetivo":80}"#)
    #expect(DischargeState.load(from: url) == DischargeState(target: 80))
    try Data(#"{"objetivo":5}"#.utf8).write(to: url)
    #expect(DischargeState.load(from: url) == nil)
    DischargeState.delete(at: url)
}

@Test func parseDischarge() throws {
    #expect(try parseCommand(["descargar"]) == .discharge(target: nil))
    #expect(try parseCommand(["descargar", "80"]) == .discharge(target: 80))
    #expect(try parseCommand(["descargar", "cancelar"]) == .cancelDischarge)
    #expect(throws: CommandError.self) { try parseCommand(["descargar", "5"]) }
    #expect(throws: CommandError.self) { try parseCommand(["descargar", "x"]) }
    #expect(throws: CommandError.self) { try parseCommand(["descargar", "80", "70"]) }
}

@Test func spanishNamesAndEnglishAliases() throws {
    #expect(try parseCommand(["estado"]) == .status)
    #expect(try parseCommand(["fijar", "85"]) == .set(ceiling: 85, floor: nil))
    #expect(try parseCommand(["instalar"]) == .install)
    #expect(try parseCommand(["desinstalar"]) == .uninstall)
    #expect(try parseCommand(["servicio"]) == .daemon)
    #expect(try parseCommand(["daemon"]) == .daemon)
    #expect(try parseCommand(["set", "85"]) == .set(ceiling: 85, floor: nil))
}
