// Tests for the calibration phases and their persistence.

import Foundation
import Testing
@testable import TopeCore

let t0 = Date(timeIntervalSince1970: 1_796_000_000)

@Test func dischargeMovesToChargeAt15() {
    let state = CalibrationState(phase: .discharge, since: t0)
    let later = t0.addingTimeInterval(600)
    #expect(state.next(percentage: 16, now: later) == state)
    #expect(state.next(percentage: 15, now: later) == CalibrationState(phase: .charge, since: later))
}

@Test func chargeMovesToHoldAt100() {
    let state = CalibrationState(phase: .charge, since: t0)
    let later = t0.addingTimeInterval(600)
    #expect(state.next(percentage: 99, now: later) == state)
    #expect(state.next(percentage: 100, now: later) == CalibrationState(phase: .hold, since: later))
}

@Test func holdEndsAfterOneHour() {
    let state = CalibrationState(phase: .hold, since: t0)
    #expect(state.next(percentage: 100, now: t0.addingTimeInterval(3599)) == state)
    #expect(state.next(percentage: 100, now: t0.addingTimeInterval(3600)) == nil)
}

@Test func adapterByPhase() {
    #expect(CalibrationState(phase: .discharge, since: t0).adapter == .cutOff)
    #expect(CalibrationState(phase: .charge, since: t0).adapter == .connected)
    #expect(CalibrationState(phase: .hold, since: t0).adapter == .connected)
}

@Test func saveAndLoadCalibration() throws {
    let url = try temporaryDirectory().appendingPathComponent("sub/calibracion.json")
    let state = CalibrationState(phase: .hold, since: t0)
    try state.save(to: url)
    #expect(CalibrationState.load(from: url) == state)
    CalibrationState.delete(at: url)
    #expect(CalibrationState.load(from: url) == nil)
    try "{basura".write(to: url, atomically: true, encoding: .utf8)
    #expect(CalibrationState.load(from: url) == nil)
}
