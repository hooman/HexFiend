extension MutableRawSpan {
    /// Copies part of an array to `position`.
    ///
    /// The bulk copy the span types do not offer yet (Swift 6.3); slicing the pointers checks both ranges.
    mutating func copy(_ bytes: [UInt8], _ range: Range<Int>, at position: Int) {
        unsafe withUnsafeMutableBytes { target in
            unsafe bytes.withUnsafeBytes { source in
                unsafe UnsafeMutableRawBufferPointer(rebasing: target[position..<position + range.count])
                    .copyMemory(from: UnsafeRawBufferPointer(rebasing: source[range]))
            }
        }
    }
}
