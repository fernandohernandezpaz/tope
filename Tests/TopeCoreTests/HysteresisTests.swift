// Tests for the pure decisions: hysteresis, method choice and the cut before sleep.

import Testing
@testable import TopeCore

@Test func cutsOffAtTheCeiling() {
    #expect(decide(percentage: 80, config: .default, current: .connected) == .cutOff)
}

@Test func reconnectsAtTheFloor() {
    #expect(decide(percentage: 75, config: .default, current: .cutOff) == .connected)
}

@Test func betweenFloorAndCeilingKeepsState() {
    #expect(decide(percentage: 77, config: .default, current: .cutOff) == .cutOff)
    #expect(decide(percentage: 77, config: .default, current: .connected) == .connected)
}

/// Review focus 4: starting between floor and ceiling keeps charging up to the ceiling.
@Test func startBetweenFloorAndCeilingStaysConnected() {
    #expect(decide(percentage: 78, config: .default, current: .connected) == .connected)
}

@Test func aboveTheCeilingCutsOff() {
    #expect(decide(percentage: 95, config: .default, current: .connected) == .cutOff)
}

@Test func nativeOnlyIfSupportedAndCeilingAtLeast80() {
    #expect(chooseMethod(config: Config(ceiling: 80, floor: 75), nativeSupported: true) == .native)
    #expect(chooseMethod(config: Config(ceiling: 70, floor: 65), nativeSupported: true) == .chie)
    #expect(chooseMethod(config: Config(ceiling: 90, floor: 85), nativeSupported: false) == .chie)
}

@Test func beforeSleepCutsOffFromCeilingMinus8() {
    #expect(shouldCutBeforeSleep(percentage: 72, config: .default, current: .connected))
    #expect(!shouldCutBeforeSleep(percentage: 71, config: .default, current: .connected))
    #expect(!shouldCutBeforeSleep(percentage: 78, config: .default, current: .cutOff))
}
