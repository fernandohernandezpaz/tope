// Apple's native charge limit, through the private PowerUI framework.

import Foundation
import ObjectiveC

/// Errors of the native limit.
public enum NativeLimitError: Error, Equatable {
    /// The PowerUI client does not answer the given selector.
    case selectorUnavailable(String)
    /// The given selector returned `NO`.
    case callFailed(String)
    /// After setting the limit, reading it back gave another value.
    case notReflected(read: Int)
}

/// Native charge limit through `PowerUISmartChargeClient` (private API).
///
/// PowerUI is private: it is loaded at runtime and every selector is checked
/// with `responds(to:)` before calling it, so an update that removes it only
/// turns `isSupported` into `false`.
// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro): `PowerUISmartChargeClient`
// exists, `isMCLSupported` returns NO and `getMCLLimitWithError:` returns 0.
public final class PowerUILimit: NativeLimitAccess {
    private static let frameworkPath = "/System/Library/PrivateFrameworks/PowerUI.framework"

    // Signatures taken from the runtime type encodings on 2026-11-30.
    // `perform(_:)` is not used: it cannot return `BOOL` or `UInt8`.
    // The `NSError **` argument is passed as nil.
    private typealias BoolGetter = @convention(c) (AnyObject, Selector) -> Bool
    private typealias SetLimit = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutableRawPointer?) -> Bool
    private typealias GetLimit = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> UInt8
    private typealias Toggle = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Bool

    private static let isSupportedSelector = NSSelectorFromString("isMCLSupported")
    private static let setLimitSelector = NSSelectorFromString("setMCLLimit:error:")
    private static let getLimitSelector = NSSelectorFromString("getMCLLimitWithError:")
    private static let enableSelector = NSSelectorFromString("enableMCL:")
    private static let disableSelector = NSSelectorFromString("disableMCL:")

    private let client: NSObject?

    /// Loads PowerUI and creates the client; if anything is missing, `isSupported` is `false`.
    public init() {
        guard Bundle(path: Self.frameworkPath)?.load() == true,
              let type = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type
        else {
            client = nil
            return
        }
        client = type.init()
    }

    /// `isMCLSupported` of the client, or `false` if it cannot be asked.
    public var isSupported: Bool {
        guard let client, client.responds(to: Self.isSupportedSelector) else { return false }
        let function = unsafeBitCast(client.method(for: Self.isSupportedSelector), to: BoolGetter.self)
        return function(client, Self.isSupportedSelector)
    }

    /// Sets the native limit, enables it and reads it back.
    ///
    /// - Parameter limit: maximum percentage (Apple accepts values ≥ 80).
    /// - Throws: `NativeLimitError.selectorUnavailable`, `.callFailed` or
    ///   `.notReflected`. Reading back with `getMCLLimitWithError:` replaces
    ///   `pmset -g battlimit`, so no process or text parsing is needed.
    public func set(_ limit: Int) throws {
        let client = try require(Self.setLimitSelector)
        _ = try require(Self.getLimitSelector)
        let setLimit = unsafeBitCast(client.method(for: Self.setLimitSelector), to: SetLimit.self)
        guard setLimit(client, Self.setLimitSelector, UInt8(clamping: limit), nil) else {
            throw NativeLimitError.callFailed("setMCLLimit:error:")
        }
        if client.responds(to: Self.enableSelector) {
            let enable = unsafeBitCast(client.method(for: Self.enableSelector), to: Toggle.self)
            guard enable(client, Self.enableSelector, nil) else {
                throw NativeLimitError.callFailed("enableMCL:")
            }
        }
        let getLimit = unsafeBitCast(client.method(for: Self.getLimitSelector), to: GetLimit.self)
        let read = Int(getLimit(client, Self.getLimitSelector, nil))
        guard read == limit else { throw NativeLimitError.notReflected(read: read) }
    }

    /// Removes the native limit with `disableMCL:`, or sets it to 100 if that selector is missing.
    ///
    /// - Throws: the errors of `set(_:)`, or `NativeLimitError.callFailed`.
    public func remove() throws {
        guard let client, client.responds(to: Self.disableSelector) else {
            try set(100)
            return
        }
        let disable = unsafeBitCast(client.method(for: Self.disableSelector), to: Toggle.self)
        guard disable(client, Self.disableSelector, nil) else {
            throw NativeLimitError.callFailed("disableMCL:")
        }
    }

    /// Returns the client if it answers the selector.
    private func require(_ selector: Selector) throws -> NSObject {
        guard let client, client.responds(to: selector) else {
            throw NativeLimitError.selectorUnavailable(NSStringFromSelector(selector))
        }
        return client
    }
}
