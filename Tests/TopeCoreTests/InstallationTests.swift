// Tests for the installation helpers: the LaunchDaemon plist and the `battery` check.

import Foundation
import Testing
@testable import TopeCore

@Test func plistHasCorrectKeys() throws {
    let plist = try #require(
        PropertyListSerialization.propertyList(from: daemonPlist(), format: nil) as? [String: Any])
    #expect(plist["Label"] as? String == "io.github.fernandohernandezpaz.tope")
    #expect(plist["ProgramArguments"] as? [String] == ["/usr/local/bin/tope", "servicio"])
    #expect(plist["RunAtLoad"] as? Bool == true)
    #expect(plist["KeepAlive"] as? Bool == true)
    #expect(plist["ThrottleInterval"] as? Int == 5)
    #expect(plist["StandardOutPath"] as? String == "/Library/Logs/tope.stderr.log")
    #expect(plist["StandardErrorPath"] as? String == "/Library/Logs/tope.stderr.log")
}

@Test func findBatteryAgentsFindsPlist() throws {
    let users = try temporaryDirectory()
    #expect(findBatteryAgents(usersDirectory: users).isEmpty)
    let agents = users.appendingPathComponent("ana/Library/LaunchAgents")
    try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
    try Data().write(to: agents.appendingPathComponent("battery.plist"))
    try FileManager.default.createDirectory(
        at: users.appendingPathComponent("beto/Library/LaunchAgents"), withIntermediateDirectories: true)
    let found = findBatteryAgents(usersDirectory: users)
    #expect(found.map(\.lastPathComponent) == ["battery.plist"])
    #expect(found.first?.path.contains("/ana/") == true)
}

/// `install` waits for launchd to remove the old daemon before bootstrapping
/// the new one: the condition is asked until it holds.
@Test func waitUntilReturnsWhenConditionHolds() {
    var calls = 0
    let held = waitUntil(timeout: 5, poll: 0.001) {
        calls += 1
        return calls == 3
    }
    #expect(held)
    #expect(calls == 3)
}

/// If the old daemon never goes away, `install` must stop waiting and fail.
@Test func waitUntilGivesUpAfterTimeout() {
    let held = waitUntil(timeout: 0.05, poll: 0.01) { false }
    #expect(!held)
}
