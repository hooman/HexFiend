/// A set of byte values, one bit for each, small enough to pass around freely.
struct ByteSet: Hashable, Sendable {
    private var low: UInt128 = 0
    private var high: UInt128 = 0

    static let all = ByteSet(low: .max, high: .max)

    init() {}

    private init(low: UInt128, high: UInt128) {
        self.low = low
        self.high = high
    }

    init(_ bytes: some Sequence<UInt8>) {
        for byte in bytes { insert(byte) }
    }

    func contains(_ byte: UInt8) -> Bool {
        // Masking shifts: the amount is always below 128, and saying so keeps this to a few instructions.
        (byte < 128 ? low : high) &>> UInt128(byte & 127) & 1 == 1
    }

    mutating func insert(_ byte: UInt8) {
        if byte < 128 { low |= 1 &<< UInt128(byte) } else { high |= 1 &<< UInt128(byte & 127) }
    }

    mutating func formUnion(_ other: ByteSet) {
        low |= other.low
        high |= other.high
    }

    var inverted: ByteSet { ByteSet(low: ~low, high: ~high) }

    var members: [UInt8] { (0...255).filter(contains) }

    /// This set with the other case of every ASCII letter in it.
    var ignoringCase: ByteSet {
        ByteSet(members + members.filter { isLetter($0) }.map { $0 ^ 0x20 })
    }

    private func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
    }
}
