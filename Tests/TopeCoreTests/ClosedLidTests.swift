// Tests for the closed-lid mode: the environment signals and the sleep control.

import Foundation
import Testing
@testable import TopeCore

@Test func keepAwakeRequiresDisplayAndCharger() {
    #expect(Environment(lidClosed: true, externalDisplay: true, physicalCharger: true).keepAwake)
    #expect(Environment(lidClosed: false, externalDisplay: true, physicalCharger: true).keepAwake)
    #expect(!Environment(lidClosed: true, externalDisplay: false, physicalCharger: true).keepAwake)
    #expect(!Environment(lidClosed: false, externalDisplay: true, physicalCharger: false).keepAwake)
}

/// Waiting for `pmset` must not run the run loop: in the daemon, a power-source
/// notification delivered during `stop()` ran a tick that cut off again.
@Test func waitingForProcessDoesNotRunTheRunLoop() throws {
    nonisolated(unsafe) var ranDuringWait = false
    RunLoop.current.perform { ranDuringWait = true }
    let status = try runWithoutRunLoop("/usr/bin/true", [])
    #expect(status == 0)
    #expect(!ranDuringWait)
}
