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
    /// Bit of `CHIE` that says whether the adapter is cut off.
    // Verified on 2026-12-01 on macOS 26.7.3 (M4 Pro), sampling every 100 ms:
    // about 300 ms after plugging in the charger the SMC turns on bit `0x10`
    // by itself for about 120 ms (`08 → 18 → 08`, or `00 → 10 → 00`), with no
    // writes. Only this bit carries the cut-off state; the others are ignored.
    static let cutOffBit: UInt8 = 0x08

    private let smc: SMCAccess

    /// Creates the control on top of an SMC access.
    ///
    /// - Parameter smc: the real SMC (`AppleSMC`) or a fake one in tests.
    public init(smc: SMCAccess) {
        self.smc = smc
    }

    /// Reads the current adapter state.
    ///
    /// Only bit `0x08` counts: set is `.cutOff`, clear is `.connected`. The
    /// SMC sets other bits by itself (such as `0x10` right after plugging
    /// in the charger), and they say nothing about the cut-off.
    ///
    /// - Returns: the state according to `CHIE`.
    /// - Throws: `SMCError` if the read fails, or
    ///   `SMCError.wrongSize(expected: 1, received: 0)` if the answer is empty.
    public func read() throws -> AdapterState {
        let bytes = try smc.read(Self.key)
        guard let first = bytes.first else {
            throw SMCError.wrongSize(expected: 1, received: 0)
        }
        return Self.state(of: first)
    }

    /// Interprets a `CHIE` byte by its cut-off bit alone.
    static func state(of byte: UInt8) -> AdapterState {
        byte & cutOffBit != 0 ? .cutOff : .connected
    }

    /// Sets the adapter state and checks that the SMC applied it.
    ///
    /// Reads `CHIE` back after writing, because the SMC can accept
    /// a write without applying it. Only the cut-off bit of the value read
    /// back is compared, because the SMC can set other bits by itself.
    ///
    /// - Parameter state: `.cutOff` writes `0x08`; `.connected`, `0x00`.
    /// - Throws: `SMCError` if the write or the read-back fails, or
    ///   `CHIEControlError.notApplied` (with the whole bytes read back) if the
    ///   cut-off bit read back does not match.
    /// - Important: On error, the caller must try `set(.connected)`.
    public func set(_ state: AdapterState) throws {
        let value = state == .cutOff ? Self.cutOffValue : Self.connectedValue
        try smc.write(Self.key, [value])
        let readBack = try smc.read(Self.key)
        guard let first = readBack.first, Self.state(of: first) == state else {
            throw CHIEControlError.notApplied(requested: state, read: readBack)
        }
    }
}
