// Configuration of the limiter: ceiling, floor and the closed-lid option, with
// validation and persistence.

import Foundation

/// Charge limits (the adapter is cut off at the ceiling and reconnected at the
/// floor) and whether the optional closed-lid mode is enabled.
public struct Config: Codable, Equatable, Sendable {
    /// Percentage at which charging stops (the adapter is cut off).
    public var ceiling: Int
    /// Percentage at which charging resumes (the adapter is reconnected).
    public var floor: Int
    /// Whether the closed-lid mode is enabled (`tope tapa activar`); off by default.
    public var closedLid: Bool

    /// Default limits: 80% ceiling and 75% floor.
    public static let `default` = Config(ceiling: 80, floor: 75)

    /// Valid range of the ceiling.
    static let ceilingRange = 50...100
    /// Lowest valid floor. It keeps a configuration from letting the battery
    /// drain while the Mac is plugged in (design decision of 2026-11-30).
    static let minimumFloor = 20
    /// Distance between ceiling and floor when the floor is omitted.
    static let defaultGap = 5

    /// The JSON keys stay in Spanish: `config.json` is a file the user sees,
    /// and the design fixes its format as `{"tope":80,"piso":75}`.
    enum CodingKeys: String, CodingKey {
        case ceiling = "tope"
        case floor = "piso"
        case closedLid = "tapaCerrada"
    }

    /// Creates a configuration without validating it. Use `make` for user input.
    public init(ceiling: Int, floor: Int, closedLid: Bool = false) {
        self.ceiling = ceiling
        self.floor = floor
        self.closedLid = closedLid
    }

    /// Decodes a configuration; a missing `tapaCerrada` is read as `false`.
    ///
    /// Files written before the closed-lid option have no such key and must
    /// keep loading with the mode off.
    ///
    /// - Throws: `DecodingError` if `tope` or `piso` are missing or not integers.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ceiling = try container.decode(Int.self, forKey: .ceiling)
        floor = try container.decode(Int.self, forKey: .floor)
        closedLid = try container.decodeIfPresent(Bool.self, forKey: .closedLid) ?? false
    }

    /// Creates a validated configuration.
    ///
    /// - Parameters:
    ///   - ceiling: from 50 to 100.
    ///   - floor: from 20 to `ceiling - 1`; if `nil`, `ceiling - 5`.
    ///   - closedLid: whether the closed-lid mode is enabled.
    /// - Returns: the configuration.
    /// - Throws: `ConfigError.ceilingOutOfRange` or `ConfigError.invalidFloor`.
    public static func make(ceiling: Int, floor: Int?, closedLid: Bool = false) throws -> Config {
        guard ceilingRange.contains(ceiling) else {
            throw ConfigError.ceilingOutOfRange(ceiling)
        }
        let floor = floor ?? ceiling - defaultGap
        guard floor >= minimumFloor, floor < ceiling else {
            throw ConfigError.invalidFloor(floor: floor, ceiling: ceiling)
        }
        return Config(ceiling: ceiling, floor: floor, closedLid: closedLid)
    }

    /// Returns a copy with new limits, validated like `make`, keeping `closedLid`.
    ///
    /// - Parameters:
    ///   - ceiling: from 50 to 100.
    ///   - floor: from 20 to `ceiling - 1`; if `nil`, `ceiling - 5`.
    /// - Returns: the new configuration.
    /// - Throws: `ConfigError.ceilingOutOfRange` or `ConfigError.invalidFloor`.
    public func updatingLimits(ceiling: Int, floor: Int?) throws -> Config {
        try Config.make(ceiling: ceiling, floor: floor, closedLid: closedLid)
    }

    /// Loads the configuration from a JSON file and validates it.
    ///
    /// Never fails: the daemon must start even with a corrupt or hand-edited file.
    ///
    /// - Parameter url: path of `config.json`.
    /// - Returns: the configuration, or `.default` together with a description of
    ///   the problem (in Spanish, for the log) if the file is missing, cannot be
    ///   decoded or has out-of-range values.
    public static func load(from url: URL) -> (config: Config, problem: String?) {
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(Config.self, from: data)
            // Decoding does not validate: an edited file could hold any number.
            return (try decoded.updatingLimits(ceiling: decoded.ceiling, floor: decoded.floor), nil)
        } catch {
            return (.default, "configuración inválida en \(url.path) (\(error)); se usa 80/75")
        }
    }

    /// Saves the configuration as JSON, creating the directory if it is missing.
    ///
    /// The write is atomic, so a crash never leaves a half-written file.
    ///
    /// - Parameter url: path of `config.json`.
    /// - Throws: the error from creating the directory or writing the file.
    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// Errors of the configuration validation.
public enum ConfigError: Error, Equatable {
    /// The ceiling is not between 50 and 100.
    case ceilingOutOfRange(Int)
    /// The floor is below 20 or not below the ceiling.
    case invalidFloor(floor: Int, ceiling: Int)
}
