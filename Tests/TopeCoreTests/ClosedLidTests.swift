// Tests for the closed-lid mode: the environment signals and the sleep control.

import Testing
@testable import TopeCore

@Test func closedLidModeRequiresAllThreeSignals() {
    #expect(Environment(lidClosed: true, externalDisplay: true, physicalCharger: true).closedLidMode)
    #expect(!Environment(lidClosed: false, externalDisplay: true, physicalCharger: true).closedLidMode)
    #expect(!Environment(lidClosed: true, externalDisplay: false, physicalCharger: true).closedLidMode)
    #expect(!Environment(lidClosed: true, externalDisplay: true, physicalCharger: false).closedLidMode)
}
