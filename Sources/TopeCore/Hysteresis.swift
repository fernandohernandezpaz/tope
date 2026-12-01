// Pure decisions of the limiter: hysteresis, method choice and the cut before sleep.

/// Decides the adapter state for the current percentage.
///
/// Between floor and ceiling the current state is kept (hysteresis), so the
/// adapter does not toggle on every percentage point.
///
/// - Parameters:
///   - percentage: current charge.
///   - config: ceiling and floor.
///   - current: state read from `CHIE`.
/// - Returns: `.cutOff` at or above the ceiling, `.connected` at or below the
///   floor, and `current` in between.
public func decide(percentage: Int, config: Config, current: AdapterState) -> AdapterState {
    if percentage >= config.ceiling { return .cutOff }
    if percentage <= config.floor { return .connected }
    return current
}
