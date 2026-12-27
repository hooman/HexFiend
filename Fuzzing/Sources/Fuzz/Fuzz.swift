import Foundation

/// The part of the libraries that a run looks at, from the variable `FUZZ_TARGET`.
private let target: Target = {
    let name = ProcessInfo.processInfo.environment["FUZZ_TARGET"] ?? ""
    guard let target = Target(rawValue: name) else {
        fatalError("FUZZ_TARGET must be one of: \(Target.allCases.map(\.rawValue).joined(separator: ", "))")
    }
    return target
}()

/// What libFuzzer calls with one input after another. It keeps those that reach new code, and makes more like them.
///
/// Crashing is how a target reports a problem, with `precondition` for a wrong result.
@_cdecl("LLVMFuzzerTestOneInput")
public func testOneInput(_ start: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
    target.run(Input(bytes: Array(UnsafeBufferPointer(start: start, count: count))))
    return 0
}

/// The bytes that the fuzzer made up, taken apart from the front.
struct Input {
    private(set) var bytes: [UInt8]

    /// The next byte, or zero if there is none.
    mutating func byte() -> UInt8 { bytes.isEmpty ? 0 : bytes.removeFirst() }

    /// Everything up to the next zero byte, or everything.
    mutating func part() -> [UInt8] {
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        defer { bytes.removeFirst(min(end + 1, bytes.count)) }
        return Array(bytes[..<end])
    }

    /// The same as text. Bytes that are not UTF-8 are replaced.
    mutating func text() -> String { String(decoding: part(), as: UTF8.self) }
}

/// Waits for asynchronous work, because libFuzzer wants an answer at once.
///
/// This blocks a thread that Swift does not know, so it takes nothing away from the work.
func wait<Result: Sendable>(for work: @escaping @Sendable () async throws -> Result) -> Swift.Result<Result, any Error>
{
    let (box, done) = (Box<Swift.Result<Result, any Error>>(), DispatchSemaphore(value: 0))
    Task {
        do { box.result = .success(try await work()) } catch { box.result = .failure(error) }
        done.signal()
    }
    done.wait()
    guard let result = box.result else { fatalError("The work ended without a result.") }
    return result
}

/// Carries a result from one thread to another. Not checked, because the semaphore in `wait` is what orders the access.
private final class Box<Result>: @unchecked Sendable {
    var result: Result?
}
