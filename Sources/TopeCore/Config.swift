// Configuration of the limiter: ceiling and floor, with validation and persistence.

/// Charge limits: the adapter is cut off at the ceiling and reconnected at the floor.
public struct Config: Codable, Equatable, Sendable {
    /// Percentage at which charging stops (the adapter is cut off).
    public var ceiling: Int
    /// Percentage at which charging resumes (the adapter is reconnected).
    public var floor: Int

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
    }

    /// Creates a configuration without validating it. Use `make` for user input.
    public init(ceiling: Int, floor: Int) {
        self.ceiling = ceiling
        self.floor = floor
    }

    /// Creates a validated configuration.
    ///
    /// - Parameters:
    ///   - ceiling: from 50 to 100.
    ///   - floor: from 20 to `ceiling - 1`; if `nil`, `ceiling - 5`.
    /// - Returns: the configuration.
    /// - Throws: `ConfigError.ceilingOutOfRange` or `ConfigError.invalidFloor`.
    public static func make(ceiling: Int, floor: Int?) throws -> Config {
        guard ceilingRange.contains(ceiling) else {
            throw ConfigError.ceilingOutOfRange(ceiling)
        }
        let floor = floor ?? ceiling - defaultGap
        guard floor >= minimumFloor, floor < ceiling else {
            throw ConfigError.invalidFloor(floor: floor, ceiling: ceiling)
        }
        return Config(ceiling: ceiling, floor: floor)
    }
}

/// Errors of the configuration validation.
public enum ConfigError: Error, Equatable {
    /// The ceiling is not between 50 and 100.
    case ceilingOutOfRange(Int)
    /// The floor is below 20 or not below the ceiling.
    case invalidFloor(floor: Int, ceiling: Int)
}
