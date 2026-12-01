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

/// How the charge is limited.
public enum Method: Equatable, Sendable {
    /// Apple's native charge limit (PowerUI); `CHIE` is not touched.
    case native
    /// Cut-off and reconnect cycle with the `CHIE` SMC key.
    case chie
}

/// Lowest ceiling for which the native limit is used.
// Design decision: below 80 the `CHIE` cycle is used even if the native limit
// exists, because reports say the native limit only accepts values ≥ 80.
let minimumNativeCeiling = 80

/// Chooses the limiting method.
///
/// - Parameters:
///   - config: ceiling and floor.
///   - nativeSupported: whether `isMCLSupported` returned `true`.
/// - Returns: `.native` only if it is supported and the ceiling is at least 80;
///   `.chie` otherwise.
public func chooseMethod(config: Config, nativeSupported: Bool) -> Method {
    nativeSupported && config.ceiling >= minimumNativeCeiling ? .native : .chie
}
