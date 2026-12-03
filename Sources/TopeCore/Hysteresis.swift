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
    /// Charge band programmed in the firmware (`bfD0`, `bfE0`, `bfF0`); `CHIE` is not touched.
    case firmware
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
///   - firmwareSupported: whether the firmware band keys exist.
/// - Returns: `.firmware` if supported, for any ceiling: it holds the charge
///   with the charger connected and also respects the floor. Otherwise
///   `.native` if it is supported and the ceiling is at least 80; `.chie` otherwise.
public func chooseMethod(config: Config, nativeSupported: Bool,
                         firmwareSupported: Bool = false) -> Method {
    if firmwareSupported { return .firmware }
    return nativeSupported && config.ceiling >= minimumNativeCeiling ? .native : .chie
}

/// Points below the ceiling from which the adapter is cut off before sleeping.
///
/// The approved tolerance is that, while asleep, the charge never exceeds the
/// ceiling by more than 10 points.
// From the power log of 2026-11-23 to 2026-11-30 (macOS 26.7.3, M4 Pro): no
// sleep on AC lasted more than 17.5 min, and charging rises about 0.8–1 point
// per minute with the 100 W charger, so up to ~18 points per sleep:
// 10 − 18 = −8. Task 8 of the plan re-measures it on the hardware.
public let sleepMargin = 8

/// Says whether to cut off the adapter right before the Mac sleeps.
///
/// - Parameters:
///   - percentage: current charge.
///   - config: ceiling and floor.
///   - current: state read from `CHIE`.
/// - Returns: `true` if it is charging and the charge is already within
///   `sleepMargin` points of the ceiling.
public func shouldCutBeforeSleep(percentage: Int, config: Config, current: AdapterState) -> Bool {
    current == .connected && percentage >= config.ceiling - sleepMargin
}
