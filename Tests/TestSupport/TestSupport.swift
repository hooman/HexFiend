package import Foundation
package import HexFiendCore

// What the tests of all libraries share. It does not import `Testing`, which only test targets can do everywhere: helpers
// return an answer, and the test says what it expects.

/// The same "random" numbers every time, so that a failure can be repeated. The algorithm is SplitMix64 (Steele, Lea and
/// Flood, 2014), which is short and good enough for tests; wrapping around is part of it.
package struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    package init(seed: UInt64) { state = seed }

    package mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ value >> 30) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ value >> 27) &* 0x94D0_49BB_1331_11EB
        return value ^ value >> 31
    }

    package mutating func bytes(_ count: Int, below limit: Int = 256) -> [UInt8] {
        (0..<count).map { _ in UInt8(Int.random(in: 0..<limit, using: &self)) }
    }
}

extension ByteRope {
    package var bytes: [UInt8] {
        get throws { try read(0..<count) }
    }
}

/// A folder for one test, removed with everything in it afterwards.
package func withTemporaryFolder<Result>(_ body: (URL) async throws -> Result) async throws -> Result {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

/// Whether nothing holds an object any more, once `body` is done with it.
///
/// For whatever holds a file, whose disk cannot be ejected as long as it lives. Waits up to two seconds, because another
/// thread may be a moment behind its result.
///
/// - Parameter body: Makes the object, uses it, and returns it.
package func isReleased<Object: AnyObject>(
    isolation: isolated (any Actor)? = #isolation, after body: () async throws -> Object
) async throws -> Bool {
    weak var object: Object?
    do { object = try await body() }
    for _ in 0..<100 where object != nil { try await Task.sleep(for: .milliseconds(20)) }
    return object == nil
}
