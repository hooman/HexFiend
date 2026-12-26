/// Somewhere bytes come from: a file, an array, or anything you can read at an offset.
///
/// A source is immutable from the reader's point of view. ``ByteRope`` stitches slices of sources together and never
/// writes to them, which is what makes a rope safe to read from any thread.
///
/// Conform your own type to view data that is neither in memory nor in a file, such as another process or a remote
/// device:
///
/// ```swift
/// struct ProcessMemory: ByteSource {
///     let count: Int
///     func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) throws(ByteError) { … }
/// }
/// let rope = ByteRope(ProcessMemory(count: 4096))
/// ```
public protocol ByteSource: Sendable {
    /// How many bytes there are.
    var count: Int { get }

    /// Copies a range of bytes into a buffer.
    ///
    /// - Parameters:
    ///   - range: Which bytes. ``ByteRope`` never asks for bytes outside `0..<count`.
    ///   - buffer: The destination. Only `range.count` bytes from `position` on may be written, and all of them must be.
    ///   - position: Where in the buffer the first byte goes.
    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) throws(ByteError)
}

/// Bytes held in memory: what the user typed or pasted.
struct MemorySource: ByteSource {
    let bytes: [UInt8]

    var count: Int { bytes.count }

    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {
        buffer.copy(bytes, range, at: position)
    }
}

/// A run of one repeated byte, which costs the same whether it is a kilobyte or a terabyte long.
struct FillSource: ByteSource {
    let byte: UInt8
    let count: Int

    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {
        for index in position..<position + range.count {
            buffer.storeBytes(of: byte, toByteOffset: index, as: UInt8.self)
        }
    }
}
