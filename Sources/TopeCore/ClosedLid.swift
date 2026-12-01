// Closed-lid mode: keeps the Mac awake while the adapter is cut off with the lid closed.

/// Signals that decide the closed-lid mode.
public struct Environment: Equatable, Sendable {
    /// The lid is closed (`AppleClamshellState`).
    public let lidClosed: Bool
    /// An external display is in use.
    public let externalDisplay: Bool
    /// The charger is physically plugged in, even with the adapter cut off.
    public let physicalCharger: Bool

    /// Creates the signals.
    public init(lidClosed: Bool, externalDisplay: Bool, physicalCharger: Bool) {
        self.lidClosed = lidClosed
        self.externalDisplay = externalDisplay
        self.physicalCharger = physicalCharger
    }

    /// Whether the closed-lid mode applies: lid closed, external display and charger plugged in.
    ///
    /// With the lid closed, cutting off the adapter makes macOS think the Mac
    /// runs on battery and sleep it. Verified on 2026-11-30 on macOS 26.7.3
    /// (M4 Pro): "Entering Sleep state due to 'Clamshell Sleep' … Using Batt".
    public var closedLidMode: Bool {
        lidClosed && externalDisplay && physicalCharger
    }
}
