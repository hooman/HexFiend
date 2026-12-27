import Dispatch
import HexFiendCore
import Synchronization

/// A hundred zeros, and something that happens on the main actor while the first of them are being read.
///
/// This puts an edit or a cancellation right into the middle of work in the background, every time and without waiting for it:
/// a test that sleeps until the right moment is slow, and wrong on a busy machine.
nonisolated final class InterruptedDisk: ByteSource {
    let count = 100
    private let interruption = Mutex<(@MainActor @Sendable () -> Void)?>(nil)

    /// Sets what happens during the next read, once. It is let go afterwards.
    func interrupt(with action: @escaping @MainActor @Sendable () -> Void) { interruption.withLock { $0 = action } }

    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {
        let action = interruption.withLock { $0.take() }
        guard let action else { return }
        // Would wait for itself on the main thread. Nothing may read there anyway.
        dispatchPrecondition(condition: .notOnQueue(.main))
        DispatchQueue.main.sync { MainActor.assumeIsolated(action) }
    }
}

/// A disk that was pulled out.
nonisolated final class BrokenDisk: ByteSource {
    static let error = ByteError(.read, .other("The disk is gone."))
    let count = 100
    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) throws(ByteError) {
        throw Self.error
    }
}
