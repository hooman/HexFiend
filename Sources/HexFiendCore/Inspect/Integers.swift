extension FixedWidthInteger {
    /// Assembles an integer from its bytes. Fewer bytes than the type has make a small, unsigned value.
    package init(bytes: some BidirectionalCollection<UInt8>, isBigEndian: Bool) {
        var result: Self = 0
        // Wrapping and truncating are exact here: at most `bitWidth` bits are ever shifted in.
        func add(_ byte: UInt8) { result = result &<< 8 | Self(truncatingIfNeeded: byte) }
        if isBigEndian { for byte in bytes { add(byte) } } else { for byte in bytes.reversed() { add(byte) } }
        self = result
    }

    /// The bytes of this integer.
    package func bytes(isBigEndian: Bool) -> [UInt8] {
        let ordered = stride(from: 0, to: Self.bitWidth, by: 8).map { UInt8(truncatingIfNeeded: self >> Self($0)) }
        return isBigEndian ? ordered.reversed() : ordered
    }
}
