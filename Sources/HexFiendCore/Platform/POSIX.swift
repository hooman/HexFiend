// The border with the C library: how its failures become Swift errors. Everything that touches a file goes through `posix`.

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// A failure to read or write bytes, with the operation and the file it happened to.
///
/// Every throwing call in this module throws this type, so a caller can handle disk errors without a catch-all.
public struct ByteError: Error, Equatable, Sendable, CustomStringConvertible {
    /// What was being attempted, as a verb a person would use: `open`, `read`, `save`.
    public let operation: String
    /// The file involved, or `nil` when the bytes have no file.
    public let path: String?
    /// The reason, in the system's words or ours.
    public let reason: String
    /// The `errno` behind the failure, or 0 when the failure did not come from a system call.
    public let code: Int32

    /// Creates an error that did not come from a system call.
    public init(operation: String, path: String? = nil, reason: String) {
        self.init(operation: operation, path: path, reason: reason, code: 0)
    }

    init(operation: String, path: String?, reason: String, code: Int32) {
        self.operation = operation
        self.path = path
        self.reason = reason
        self.code = code
    }

    /// The whole story in one sentence.
    public var description: String {
        let subject = path.map { " “\($0)”" } ?? ""
        return "Could not \(operation)\(subject): \(reason)"
    }
}

/// Runs a call that follows the C convention of returning -1 and setting `errno`, and turns that into a thrown error.
///
/// The one place that convention is spelled out; `EINTR` is retried because it means "ask again", not "failed".
@discardableResult
func posix<Result: FixedWidthInteger & SignedInteger>(
    _ operation: String, _ path: String?, _ call: () -> Result
) throws(ByteError) -> Result {
    while true {
        let result = call()
        guard result == -1 else { return result }
        let code = errno
        guard code == EINTR else {
            throw ByteError(
                operation: operation, path: path, reason: unsafe String(cString: strerror(code)), code: code)
        }
    }
}
