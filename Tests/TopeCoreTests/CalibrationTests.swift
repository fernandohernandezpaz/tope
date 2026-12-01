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
