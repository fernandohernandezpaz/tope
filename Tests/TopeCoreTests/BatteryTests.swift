// Tests for parsing the IOPS description of the battery.

import Testing
@testable import TopeCore

@Test func parseACChargingDictionary() throws {
    let reading = try IOPSBattery.parse(
        ["Current Capacity": 81, "Power Source State": "AC Power"], adapter: true)
    #expect(reading == BatteryReading(percentage: 81, chargerConnected: true, onBattery: false))
}

@Test func parseWithoutCapacityThrows() {
    #expect(throws: BatteryError.noData) {
        try IOPSBattery.parse(["Power Source State": "AC Power"], adapter: true)
    }
}
