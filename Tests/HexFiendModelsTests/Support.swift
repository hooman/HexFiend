import Foundation
import HexFiendCore
import Synchronization

/// A hundred zeros that arrive only when the test says so.
nonisolated final class SlowDisk: ByteSource {
    let count = 100
    private let state = Mutex((isAsked: false, isReady: false))

    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {
        state.withLock { $0.isAsked = true }
        while !state.withLock({ $0.isReady }) { usleep(1000) }
    }

    func waitUntilAsked() async throws {
        while !state.withLock({ $0.isAsked }) { try await Task.sleep(for: .milliseconds(1)) }
    }

    func answer() { state.withLock { $0.isReady = true } }
}

/// A disk that was pulled out.
nonisolated final class BrokenDisk: ByteSource {
    static let error = ByteError(.read, .other("The disk is gone."))
    let count = 100
    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) throws(ByteError) {
        throw Self.error
    }
}
