// Installation helpers: the LaunchDaemon plist and the check for a running `battery`.

import Foundation

/// Builds the LaunchDaemon property list as XML.
///
/// `KeepAlive` makes launchd relaunch the daemon if it dies (even with
/// `kill -9`), and a low `ThrottleInterval` (5 s) retries a crash quickly: the
/// first thing the daemon does is write `CHIE = 00`. stdout and stderr go to
/// `Paths.errorLog` and not to `tope.log`, because `FileLog` rotates that file
/// while launchd would keep it open.
///
/// - Returns: the XML plist.
public func daemonPlist() -> Data {
    let plist: [String: Any] = [
        "Label": Paths.label,
        "ProgramArguments": [Paths.binary, "daemon"],
        "RunAtLoad": true,
        "KeepAlive": true,
        "ThrottleInterval": 5,
        "StandardOutPath": Paths.errorLog,
        "StandardErrorPath": Paths.errorLog,
    ]
    // Serializing a literal dictionary of plist types cannot fail.
    return try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
}
