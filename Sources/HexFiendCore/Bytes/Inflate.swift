/// Decompresses DEFLATE data (RFC 1951), bare or in a zlib or gzip wrapper.
///
/// Written out here rather than borrowed from a system library so that templates behave the same on every platform. It
/// favours clarity over speed, which is fine for the headers and small tables it is used on.
///
/// The input is untrusted: every length, distance and code in it is checked against the bytes that exist before it is
/// used, and the output is limited.
public enum Inflate {
    /// How the data is wrapped.
    public enum Wrapper: Sendable {
        /// Nothing but the compressed data.
        case none
        /// A two-byte header, as in PNG (RFC 1950).
        case zlib
        /// A header with an optional file name (RFC 1952).
        case gzip
    }

    /// Decompresses some bytes.
    ///
    /// - Parameters:
    ///   - bytes: The compressed bytes. Anything after their end is ignored.
    ///   - wrapper: How they are wrapped. The checksum at the end is not verified: in an editor, damaged data is worth
    ///     seeing.
    ///   - limit: The most bytes to produce, as a defence against data made to expand without end.
    /// - Returns: The original bytes, or `nil` if the data is malformed or too large.
    public static func decompress(_ bytes: [UInt8], wrapper: Wrapper = .zlib, limit: Int = 256 << 20) -> [UInt8]? {
        let start: Int? =
            switch wrapper {
            case .none: 0
            case .zlib: bytes.count > 2 && bytes[0] & 15 == 8 && bytes[1] & 0x20 == 0 ? 2 : nil
            case .gzip: endOfGzipHeader(bytes)
            }
        guard let start else { return nil }
        var decoder = Decoder(input: bytes, position: start, limit: limit)
        return decoder.run() ? decoder.output : nil
    }

    private static func endOfGzipHeader(_ bytes: [UInt8]) -> Int? {
        guard bytes.count > 18, bytes.starts(with: [0x1F, 0x8B, 8]) else { return nil }
        let flags = bytes[3]
        var position = 10
        if flags & 4 != 0 { position += 2 + Int(bytes[10]) + Int(bytes[11]) << 8 }
        for flag: UInt8 in [8, 16] where flags & flag != 0 {  // a file name, then a comment, both ending in zero
            guard position < bytes.count, let end = bytes[position...].firstIndex(of: 0) else { return nil }
            position = end + 1
        }
        if flags & 2 != 0 { position += 2 }
        return position < bytes.count ? position : nil
    }

    /// The canonical Huffman code for a list of code lengths.
    private struct Huffman {
        /// For each length, how many codes have it.
        private var counts = [Int](repeating: 0, count: 16)
        /// The symbols, in the order of their codes.
        private var symbols: [Int] = []

        init(_ lengths: some Collection<Int>) {
            for length in lengths { counts[length] += 1 }
            counts[0] = 0
            for length in 1...15 {
                for (symbol, own) in lengths.enumerated() where own == length { symbols.append(symbol) }
            }
        }

        /// Reads one symbol, a bit at a time: at each length, the codes are consecutive numbers from `first`.
        ///
        /// - Invariant: `code >= first`, also for code lengths that make no sense. It holds at the start, and going on to
        ///   the next length keeps it, because we only do so when `code >= first + counts[length]`. So the index into
        ///   `symbols` is never negative, and it is below `index + counts[length]`, which never exceeds their number.
        func symbol(from decoder: inout Decoder) -> Int? {
            var (code, first, index) = (0, 0, 0)
            for length in 1...15 {
                guard let bit = decoder.bits(1) else { return nil }
                code |= bit
                if code - first < counts[length] { return symbols[index + code - first] }
                index += counts[length]
                first = (first + counts[length]) << 1
                code <<= 1
            }
            return nil
        }
    }

    private struct Decoder {
        let input: [UInt8]
        var position: Int
        let limit: Int
        var output: [UInt8] = []
        private var buffer: UInt32 = 0
        private var bitCount = 0

        init(input: [UInt8], position: Int, limit: Int) {
            self.input = input
            self.position = position
            self.limit = limit
        }

        /// Takes the next bits of the input, the first one lowest, or returns `nil` at its end.
        ///
        /// - Precondition: `count` is at most 15.
        mutating func bits(_ count: Int) -> Int? {
            while bitCount < count {
                guard position < input.count else { return nil }
                buffer |= UInt32(input[position]) << bitCount  // at most 15 + 8 bits are ever held
                position += 1
                bitCount += 8
            }
            defer {
                buffer >>= count
                bitCount -= count
            }
            return Int(buffer & (1 << count - 1))
        }

        /// Decodes block after block until one says it is the last.
        mutating func run() -> Bool {
            while let isLast = bits(1), let kind = bits(2) {
                let succeeded =
                    switch kind {
                    case 0: stored()
                    case 1: compressed(Self.fixedLiterals, Self.fixedDistances)
                    case 2: dynamic()
                    default: false
                    }
                guard succeeded else { return false }
                if isLast == 1 { return true }
            }
            return false
        }

        private mutating func stored() -> Bool {
            // The rest of the byte is padding. It is all there is to drop: `bits` never holds a whole byte in reserve.
            (buffer, bitCount) = (0, 0)
            guard position + 4 <= input.count else { return false }
            let length = Int(input[position]) | Int(input[position + 1]) << 8
            let complement = Int(input[position + 2]) | Int(input[position + 3]) << 8
            // How the format detects damage (RFC 1951, 3.2.4).
            guard length ^ complement == 0xFFFF else { return false }
            position += 4
            guard position + length <= input.count, output.count + length <= limit else { return false }
            output += input[position..<position + length]
            position += length
            return true
        }

        private static let fixedLiterals = Huffman(
            (0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 })
        private static let fixedDistances = Huffman(repeatElement(5, count: 30))

        // How many bytes, or how far back, each symbol means, and how many further bits refine it (RFC 1951, 3.2.5).
        private static let lengths = [
            3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195,
            227,
            258,
        ]
        private static let lengthBits = [
            0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
        ]
        private static let distances = [
            1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097,
            6145, 8193, 12289, 16385, 24577,
        ]

        private mutating func compressed(_ literals: Huffman, _ distances: Huffman) -> Bool {
            while let symbol = literals.symbol(from: &self) {
                if symbol == 256 { return true }
                if symbol < 256 {
                    guard output.count < limit else { return false }
                    output.append(UInt8(symbol))
                    continue
                }
                guard symbol - 257 < Self.lengths.count, let extra = bits(Self.lengthBits[symbol - 257]),
                    let code = distances.symbol(from: &self), code < Self.distances.count,
                    let more = bits(max(0, code / 2 - 1))
                else { return false }
                let length = Self.lengths[symbol - 257] + extra
                let distance = Self.distances[code] + more
                guard distance <= output.count, output.count + length <= limit else { return false }
                // Byte by byte, because the copy may overlap what it is producing; that is how runs are encoded.
                for _ in 0..<length { output.append(output[output.count - distance]) }
            }
            return false
        }

        private mutating func dynamic() -> Bool {
            guard let literalCount = bits(5), let distanceCount = bits(5), let codeCount = bits(4) else { return false }
            let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
            var codeLengths = [Int](repeating: 0, count: 19)
            for index in order.prefix(codeCount + 4) {
                guard let length = bits(3) else { return false }
                codeLengths[index] = length
            }
            let code = Huffman(codeLengths)
            let total = literalCount + 257 + distanceCount + 1
            var lengths: [Int] = []
            while lengths.count < total {
                guard let symbol = code.symbol(from: &self) else { return false }
                switch symbol {
                case 16:
                    guard let previous = lengths.last, let count = bits(2) else { return false }
                    lengths += repeatElement(previous, count: count + 3)
                case 17:
                    guard let count = bits(3) else { return false }
                    lengths += repeatElement(0, count: count + 3)
                case 18:
                    guard let count = bits(7) else { return false }
                    lengths += repeatElement(0, count: count + 11)
                default:
                    lengths.append(symbol)
                }
            }
            guard lengths.count == total else { return false }
            return compressed(Huffman(lengths[..<(literalCount + 257)]), Huffman(lengths[(literalCount + 257)...]))
        }
    }
}
