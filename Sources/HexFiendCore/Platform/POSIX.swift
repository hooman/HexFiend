// The border with the C library: how its failures become Swift errors. Everything that touches a file goes through `posix`.

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// A failure to read or write bytes, with the operation and the file it happened to.
///
/// Every throwing call in this module throws this type, so a caller can handle disk errors without a catch-all.
///
/// The error says what happened, not in which words. ``description`` is English, for logs and the command line. An app that
/// imports `HexFiend` gets a sentence in the user's language from `localizedDescription`.
public struct ByteError: Error, Equatable, Sendable, CustomStringConvertible {
    /// What was being attempted.
    public enum Operation: String, Sendable {
        /// Finding the bytes and how many there are.
        case open
        /// Reading bytes of something that is open.
        case read
        /// Writing bytes.
        case save
    }

    /// What stood in the way.
    public enum Reason: Equatable, Sendable {
        /// A system call failed with this `errno`.
        case system(Int32)
        /// The path contains a zero byte, which no name of a file can.
        case zeroInName
        /// The path leads to a folder.
        case folder
        /// The path leads to a pipe or a socket, which has no bytes to come back to.
        case notAFile
        /// The file ended before the bytes that it had when it was opened.
        case fileIsShorter
        /// The bytes should be written in place, but their number is not the size of the file or disk.
        case countChanged
        /// Writing in place would need too much memory for bytes that have moved.
        case tooManyMoved
        /// The system accepted no bytes and gave no reason.
        case nothingWritten
        /// Something else, as a complete sentence: for a ``ByteSource`` of your own.
        case other(String)
    }

    /// What was being attempted.
    public let operation: Operation
    /// The file involved, or `nil` when the bytes have no file.
    public let path: String?
    /// What stood in the way.
    public let reason: Reason

    /// Creates an error.
    public init(_ operation: Operation, path: String? = nil, _ reason: Reason) {
        self.operation = operation
        self.path = path
        self.reason = reason
    }

    /// The whole story in one English sentence.
    public var description: String {
        let subject = path.map { " “\($0)”" } ?? ""
        return "Could not \(operation)\(subject): \(reason)"
    }
}

extension ByteError.Reason: CustomStringConvertible {
    /// The reason in English.
    public var description: String {
        switch self {
        case .system(let code): unsafe String(cString: strerror(code))
        case .zeroInName: "The name contains a zero byte."
        case .folder: "It is a folder."
        case .notAFile: "It is a pipe or socket, not a file."
        case .fileIsShorter: "The file is shorter than when it was opened."
        case .countChanged: "The number of bytes cannot change."
        case .tooManyMoved: "Too many bytes have moved to rearrange them in place."
        case .nothingWritten: "Nothing was written."
        case .other(let sentence): sentence
        }
    }
}

/// Runs a call that follows the C convention of returning -1 and setting `errno`, and turns that into a thrown error.
///
/// The one place that convention is spelled out; `EINTR` is retried because it means "ask again", not "failed".
@discardableResult
func posix<Result: FixedWidthInteger & SignedInteger>(
    _ operation: ByteError.Operation, _ path: String?, _ call: () -> Result
) throws(ByteError) -> Result {
    while true {
        let result = call()
        guard result == -1 else { return result }
        let code = errno
        guard code == EINTR else { throw ByteError(operation, path: path, .system(code)) }
    }
}
