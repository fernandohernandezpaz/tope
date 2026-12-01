// Access to the Apple SMC through IOKit: reads and writes 4-character keys.

import CSMC
import Foundation
import IOKit

/// Converts a 4-character SMC key into its big-endian integer.
///
/// The SMC identifies each key by its 4 ASCII bytes read as a big-endian
/// `UInt32`: `"CHIE"` → `0x43484945`.
///
/// - Parameter key: a key of exactly 4 ASCII characters.
/// - Returns: the key code.
public func fourCC(_ key: String) -> UInt32 {
    key.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
}

/// Reads and writes SMC keys.
///
/// It is a protocol so the logic can be tested with a fake SMC.
public protocol SMCAccess: AnyObject {
    /// Reads the bytes of a key.
    ///
    /// - Parameter key: a 4-character key, such as `"CHIE"`.
    /// - Returns: the bytes of the key, as many as its size.
    /// - Throws: `SMCError` if the call fails or the key does not exist.
    func read(_ key: String) throws -> [UInt8]

    /// Writes the bytes of a key.
    ///
    /// - Parameters:
    ///   - key: a 4-character key, such as `"CHIE"`.
    ///   - bytes: the new value; it must have the size of the key.
    /// - Throws: `SMCError` if the call fails, the key does not exist or the size does not match.
    func write(_ key: String, _ bytes: [UInt8]) throws
}

/// Errors of the SMC access.
public enum SMCError: Error, Equatable {
    /// The `AppleSMC` service was not found in the IOKit registry.
    case serviceNotFound
    /// `IOServiceOpen` returned the given code.
    case openFailed(Int32)
    /// `IOConnectCallStructMethod` returned the given code.
    case callFailed(Int32)
    /// The SMC answered that the key does not exist (`result == 0x84`).
    case keyNotFound(String)
    /// The SMC answered with another non-zero result code.
    case result(UInt8)
    /// The data size does not match the size of the key.
    case wrongSize(expected: Int, received: Int)
}

/// Real access to the SMC through the IOKit `AppleSMC` service.
///
/// Reading does not require root; writing does.
public final class AppleSMC: SMCAccess {
    /// SMC result code for a key that does not exist.
    // Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): `CHTE`, `CH0B`, `CH0C`
    // and `CHWA` answer `result = 0x84`.
    private static let keyNotFoundResult: UInt8 = 0x84

    private let connection: io_connect_t

    /// Opens a connection to `AppleSMC`.
    ///
    /// - Throws: `SMCError.serviceNotFound` or `SMCError.openFailed`.
    public init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCError.serviceNotFound }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        let code = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard code == KERN_SUCCESS else { throw SMCError.openFailed(code) }
        self.connection = connection
    }

    deinit {
        IOServiceClose(connection)
    }

    /// Reads the bytes of a key: asks for its size, then for its data.
    ///
    /// - Throws: `SMCError`; also `wrongSize` if the key is larger than 32 bytes.
    public func read(_ key: String) throws -> [UInt8] {
        let size = try sizeOf(key)
        guard size <= 32 else {
            throw SMCError.wrongSize(expected: 32, received: size)
        }
        var input = SMCKeyData_t()
        input.key = fourCC(key)
        input.keyInfo.dataSize = UInt32(size)
        input.data8 = UInt8(SMC_CMD_READ_BYTES)
        let output = try call(input, key: key)
        return withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
    }

    /// Writes the bytes of a key, after checking that its size matches.
    ///
    /// - Important: Requires root; without it the call fails with `SMCError.callFailed`.
    public func write(_ key: String, _ bytes: [UInt8]) throws {
        // The size is checked before writing: the SMC could accept too many or
        // too few bytes and leave the key with an unexpected value.
        let size = try sizeOf(key)
        guard size == bytes.count, size <= 32 else {
            throw SMCError.wrongSize(expected: size, received: bytes.count)
        }
        var input = SMCKeyData_t()
        input.key = fourCC(key)
        input.keyInfo.dataSize = UInt32(size)
        input.data8 = UInt8(SMC_CMD_WRITE_BYTES)
        withUnsafeMutableBytes(of: &input.bytes) { destination in
            destination.copyBytes(from: bytes)
        }
        _ = try call(input, key: key)
    }

    /// Asks for the size of a key with `SMC_CMD_READ_KEYINFO`.
    private func sizeOf(_ key: String) throws -> Int {
        var input = SMCKeyData_t()
        input.key = fourCC(key)
        input.data8 = UInt8(SMC_CMD_READ_KEYINFO)
        let output = try call(input, key: key)
        return Int(output.keyInfo.dataSize)
    }

    /// Sends a struct to the SMC and translates the error codes.
    private func call(_ input: SMCKeyData_t, key: String) throws -> SMCKeyData_t {
        var input = input
        var output = SMCKeyData_t()
        // The size is 80 bytes, pinned by the _Static_assert in `smc.h`.
        let inputSize = MemoryLayout<SMCKeyData_t>.size
        var outputSize = MemoryLayout<SMCKeyData_t>.size
        let code = IOConnectCallStructMethod(
            connection, UInt32(KERNEL_INDEX_SMC),
            &input, inputSize,
            &output, &outputSize
        )
        guard code == KERN_SUCCESS else { throw SMCError.callFailed(code) }
        if output.result == Self.keyNotFoundResult { throw SMCError.keyNotFound(key) }
        guard output.result == 0 else { throw SMCError.result(output.result) }
        return output
    }
}
