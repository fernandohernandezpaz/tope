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
        "ProgramArguments": [Paths.binary, "servicio"],
        "RunAtLoad": true,
        "KeepAlive": true,
        "ThrottleInterval": 5,
        "StandardOutPath": Paths.errorLog,
        "StandardErrorPath": Paths.errorLog,
    ]
    // Serializing a literal dictionary of plist types cannot fail.
    return try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
}

/// Finds the LaunchAgent of `battery` in every user's home.
///
/// `install` refuses to continue if it finds one, so the two tools never write
/// `CHIE` at the same time.
///
/// - Parameter usersDirectory: directory with the homes; `/Users` by default.
/// - Returns: each `<user>/Library/LaunchAgents/battery.plist` that exists.
public func findBatteryAgents(usersDirectory: URL = URL(fileURLWithPath: "/Users")) -> [URL] {
    let manager = FileManager.default
    let users = (try? manager.contentsOfDirectory(atPath: usersDirectory.path)) ?? []
    return users.sorted().compactMap { user in
        let plist = usersDirectory.appendingPathComponent("\(user)/Library/LaunchAgents/battery.plist")
        return manager.fileExists(atPath: plist.path) ? plist : nil
    }
}

/// Asks a condition repeatedly until it holds or the time runs out.
///
/// `install` uses it after `launchctl bootout`, which returns before launchd
/// removes the service: bootstrapping the new plist before that fails with
/// error 37, "Operation already in progress" (seen on 2026-12-01).
///
/// - Parameters:
///   - timeout: seconds to keep asking.
///   - poll: seconds between two questions.
///   - condition: what to wait for.
/// - Returns: `true` as soon as the condition holds; `false` on timeout.
public func waitUntil(timeout: TimeInterval, poll: TimeInterval = 0.1,
                      _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        guard Date() < deadline else { return false }
        Thread.sleep(forTimeInterval: poll)
    }
    return true
}
