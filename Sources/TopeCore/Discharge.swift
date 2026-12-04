// Forced discharge: cuts the adapter off until the battery drops to a target,
// then returns to the normal cycle. Started with `tope descargar [objetivo]`.

import Foundation

/// A forced discharge in progress.
///
/// The firmware band and the native limit only stop charging: with the charger
/// connected the battery stays where it is (for example at 83% with an 80%
/// ceiling). The discharge cuts the adapter off with `CHIE = 08` so the Mac
/// runs on battery until it reaches `target`.
public struct DischargeState: Codable, Equatable, Sendable {
    /// Lowest valid target; the same as the lowest floor.
    public static let minimumTarget = Config.minimumFloor
    /// Highest valid target.
    public static let maximumTarget = 100

    /// Percentage at which the discharge ends and the adapter is reconnected.
    public var target: Int

    /// The JSON key stays in Spanish: `descarga.json` is a file the user sees.
    enum CodingKeys: String, CodingKey {
        case target = "objetivo"
    }

    /// Creates a discharge state.
    public init(target: Int) {
        self.target = target
    }

    /// Whether the discharge has finished at this percentage.
    ///
    /// It also finishes at the hard floor, whatever the target.
    public func finished(percentage: Int) -> Bool {
        percentage <= max(target, hardFloor)
    }

    /// Loads the saved discharge, so it survives a daemon or Mac restart.
    ///
    /// - Returns: the state, or `nil` if the file is missing, invalid or out of range.
    public static func load(from url: URL) -> DischargeState? {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(DischargeState.self, from: data),
              (minimumTarget...maximumTarget).contains(state.target) else { return nil }
        return state
    }

    /// Saves the discharge atomically, creating the directory if it is missing.
    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    /// Deletes the saved discharge, if any.
    public static func delete(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
