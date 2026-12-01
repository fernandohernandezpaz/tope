// Plain-text log of the daemon, with its own size-based rotation.

import Foundation

/// Destination of the daemon messages (in Spanish).
///
/// It is a protocol so tests can check what was logged.
public protocol Logger: AnyObject {
    /// Logs a normal event.
    func info(_ message: String)
    /// Logs a failure.
    func error(_ message: String)
}

/// Log in a text file, one line per message.
///
/// Line format: `2026-11-30T14:05:00-06:00 [INFO] message` (ISO 8601 with the
/// local time zone). Above `maxBytes` the file is renamed to `<url>.1`,
/// replacing the previous copy, and a new one is started.
/// - Important: It never throws: if writing fails, the message goes to `stderr`,
///   which launchd saves in `tope.stderr.log`.
public final class FileLog: Logger {
    private let url: URL
    private let maxBytes: Int
    private let now: () -> Date
    private let formatter: ISO8601DateFormatter

    /// Creates the log.
    ///
    /// - Parameters:
    ///   - url: path of the log file.
    ///   - maxBytes: size above which the file is rotated.
    ///   - now: clock, injectable for tests.
    public init(url: URL, maxBytes: Int = 1_000_000, now: @escaping () -> Date = Date.init) {
        self.url = url
        self.maxBytes = maxBytes
        self.now = now
        formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        formatter.formatOptions = [.withInternetDateTime]
    }

    /// Logs a normal event with level `INFO`.
    public func info(_ message: String) { append("INFO", message) }

    /// Logs a failure with level `ERROR`.
    public func error(_ message: String) { append("ERROR", message) }

    private func append(_ level: String, _ message: String) {
        let line = Data("\(formatter.string(from: now())) [\(level)] \(message)\n".utf8)
        do {
            try rotateIfNeeded(adding: line.count)
            if !FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch {
            FileHandle.standardError.write(line)
        }
    }

    /// Renames the file to `<url>.1`, replacing the previous copy, if adding
    /// `bytes` would exceed `maxBytes`.
    private func rotateIfNeeded(adding bytes: Int) throws {
        let manager = FileManager.default
        guard let size = try? manager.attributesOfItem(atPath: url.path)[.size] as? Int,
              size > 0, size + bytes > maxBytes
        else { return }
        let rotated = URL(fileURLWithPath: url.path + ".1")
        if manager.fileExists(atPath: rotated.path) { try manager.removeItem(at: rotated) }
        try manager.moveItem(at: url, to: rotated)
    }
}
