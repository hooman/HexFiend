// Unsafe memory access that the rest of the module needs and Swift has no safe spelling for yet. Keeping it here means
// that there is one place to check, and one to delete.

extension MutableRawSpan {
    /// Copies part of an array to `position`.
    ///
    /// The span types have no bulk copy (Swift 6.3.3, December 2026); remove this when they do. Slicing the pointers checks
    /// both ranges, so a wrong one traps instead of overwriting memory.
    mutating func copy(_ bytes: [UInt8], _ range: Range<Int>, at position: Int) {
        unsafe withUnsafeMutableBytes { target in
            unsafe bytes.withUnsafeBytes { source in
                unsafe UnsafeMutableRawBufferPointer(rebasing: target[position..<position + range.count])
                    .copyMemory(from: UnsafeRawBufferPointer(rebasing: source[range]))
            }
        }
    }
}
