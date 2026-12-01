// Tests for the installation helpers: the LaunchDaemon plist and the `battery` check.

import Foundation
import Testing
@testable import TopeCore

@Test func plistHasCorrectKeys() throws {
    let plist = try #require(
        PropertyListSerialization.propertyList(from: daemonPlist(), format: nil) as? [String: Any])
    #expect(plist["Label"] as? String == "io.github.fernandohernandezpaz.tope")
    #expect(plist["ProgramArguments"] as? [String] == ["/usr/local/bin/tope", "daemon"])
    #expect(plist["RunAtLoad"] as? Bool == true)
    #expect(plist["KeepAlive"] as? Bool == true)
    #expect(plist["ThrottleInterval"] as? Int == 5)
    #expect(plist["StandardOutPath"] as? String == "/Library/Logs/tope.stderr.log")
    #expect(plist["StandardErrorPath"] as? String == "/Library/Logs/tope.stderr.log")
}
