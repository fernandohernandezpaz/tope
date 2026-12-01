// Cuts and reconnects the power adapter through the `CHIE` SMC key.

/// State of the power adapter according to `CHIE`.
public enum AdapterState: Equatable, Sendable {
    /// `CHIE = 0x00`: the adapter powers the Mac and charges the battery.
    case connected
    /// `CHIE = 0x08`: the adapter is cut off and the Mac runs on battery.
    case cutOff
}

/// Errors of `CHIEControl`.
public enum CHIEControlError: Error, Equatable {
    /// The SMC accepted the write, but reading `CHIE` back did not give the requested value.
    case notApplied(requested: AdapterState, read: [UInt8])
}

/// Reads and sets the adapter state through the `CHIE` key.
public struct CHIEControl {
    /// One-byte (`hex_`) SMC key that cuts off the adapter.
    // Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): `CHIE` exists, is
    // 1 byte long, has type `hex_` and can be read without root.
    static let key = "CHIE"
    /// Value of `CHIE` with the adapter cut off.
    static let cutOffValue: UInt8 = 0x08
    /// Value of `CHIE` with the adapter connected.
    static let connectedValue: UInt8 = 0x00

    private let smc: SMCAccess

    /// Creates the control on top of an SMC access.
    ///
    /// - Parameter smc: the real SMC (`AppleSMC`) or a fake one in tests.
    public init(smc: SMCAccess) {
        self.smc = smc
    }

    /// Reads the current adapter state.
    ///
    /// `0x00` is `.connected`; any other byte is read as `.cutOff`, so an
    /// unknown value is never taken as connected.
    ///
    /// - Returns: the state according to `CHIE`.
    /// - Throws: `SMCError` if the read fails, or
    ///   `SMCError.wrongSize(expected: 1, received: 0)` if the answer is empty.
    public func read() throws -> AdapterState {
        let bytes = try smc.read(Self.key)
        guard let first = bytes.first else {
            throw SMCError.wrongSize(expected: 1, received: 0)
        }
        return first == Self.connectedValue ? .connected : .cutOff
    }

    /// Sets the adapter state and checks that the SMC applied it.
    ///
    /// Reads `CHIE` back after writing, because the SMC can accept
    /// a write without applying it.
    ///
    /// - Parameter state: `.cutOff` writes `0x08`; `.connected`, `0x00`.
    /// - Throws: `SMCError` if the write or the read-back fails, or
    ///   `CHIEControlError.notApplied` if the value read back does not match.
    /// - Important: On error, the caller must try `set(.connected)`.
    public func set(_ state: AdapterState) throws {
        let value = state == .cutOff ? Self.cutOffValue : Self.connectedValue
        try smc.write(Self.key, [value])
        let readBack = try smc.read(Self.key)
        guard readBack == [value] else {
            throw CHIEControlError.notApplied(requested: state, read: readBack)
        }
    }
}
