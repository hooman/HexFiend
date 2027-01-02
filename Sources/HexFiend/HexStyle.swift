internal import AppKit
public import HexFiendCore

/// How a ``HexView`` shows bytes: which columns, how many bytes in a line, the font and the colours.
///
/// A style is a plain value that you can store with `Codable`. Apps keep it in their settings for years, so the names of
/// the properties and cases are a file format: they do not change, and what is missing or unknown gets its default.
///
/// The default suits most uses:
///
/// ```swift
/// var style = HexStyle()
/// style.columns = .fixed(16)
/// style.byteColors = .kind
/// hexView.style = style
/// ```
public struct HexStyle: Equatable, Codable, Sendable {
    /// How many bytes to put in a line.
    public enum Columns: Hashable, Codable, Sendable {
        /// As many as fit, in multiples of eight if possible.
        case automatic
        /// Always the same number, from 1 to 1024, even if some of them end up outside the view.
        case fixed(Int)
    }

    /// How to write offsets.
    public enum OffsetFormat: String, CaseIterable, Codable, Sendable {
        /// `0000012C`
        case hexadecimal
        /// `00000300`
        case decimal
    }

    /// What to do with bytes that are zero, of which many files are full.
    public enum ZeroStyle: String, CaseIterable, Codable, Sendable {
        /// Show them like all others.
        case normal
        /// Show them faintly, so that everything else stands out.
        case dimmed
        /// Leave their place empty.
        case hidden
    }

    /// The name of the font, or `nil` for the system's monospaced one.
    public var fontName: String?
    /// The size of the font in points, from 6 to 72.
    public var fontSize: Double = 12
    /// How many bytes to put in a line.
    public var columns = Columns.automatic
    /// How many bytes stand close together before a gap, or 0 for no gaps at all.
    public var bytesPerGroup = 4
    /// Whether each line begins with its offset.
    public var showsOffsets = true
    /// How to write the offsets.
    public var offsetFormat = OffsetFormat.hexadecimal
    /// The offset to show for the first byte; for part of something larger, such as a memory region.
    public var firstOffset = 0
    /// Whether to show the bytes in hexadecimal.
    public var showsHex = true
    /// Whether to show the bytes in binary.
    public var showsBinary = false
    /// Whether to show the bytes as text.
    public var showsText = true
    /// The ``TextEncoding/id`` of the encoding to show and type text in.
    public var encodingID = TextEncoding.ascii.id
    /// How to colour bytes by their value.
    public var byteColors = ByteColors.none
    /// What to do with bytes that are zero.
    public var zeros = ZeroStyle.dimmed
    /// Whether to colour bytes that have changed since the file was opened or saved.
    public var showsEdits = true
    /// Whether bookmarks have a flag with their number. Without it, only their colours tell them apart.
    public var showsCallouts = true

    /// Creates the default style.
    public init() {}

    /// Reads a style that this or any other version has stored.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // One setting that a newer version writes differently must not take all the others with it.
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let stored = try? values.decode(Value.self, forKey: key) { value = stored }
        }
        read(.fontName, into: &fontName)
        read(.fontSize, into: &fontSize)
        read(.columns, into: &columns)
        read(.bytesPerGroup, into: &bytesPerGroup)
        read(.showsOffsets, into: &showsOffsets)
        read(.offsetFormat, into: &offsetFormat)
        read(.firstOffset, into: &firstOffset)
        read(.showsHex, into: &showsHex)
        read(.showsBinary, into: &showsBinary)
        read(.showsText, into: &showsText)
        read(.encodingID, into: &encodingID)
        read(.byteColors, into: &byteColors)
        read(.zeros, into: &zeros)
        read(.showsEdits, into: &showsEdits)
        read(.showsCallouts, into: &showsCallouts)
    }

    /// The encoding to show and type text in. If the stored one does not exist, ASCII.
    public var encoding: TextEncoding {
        get { TextEncoding(named: encodingID) ?? .ascii }
        set { encodingID = newValue.id }
    }

    /// The font. If the one that was asked for is not there, the system's monospaced one.
    @MainActor var font: NSFont {
        let size = min(max(fontSize, 6), 72)
        return fontName.flatMap { NSFont(name: $0, size: size) }
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Writes an offset the way this style does.
    public func text(forOffset offset: Int, digits: Int = 8) -> String {
        // `firstOffset` can be any number. Wrapping shows a strange offset, where trapping would take the app down.
        String(offset &+ firstOffset, radix: offsetFormat == .decimal ? 10 : 16, uppercase: true).padded(to: digits)
    }

    /// How many digits the offsets need in a document of so many bytes. At least eight.
    func offsetDigits(forCount count: Int) -> Int {
        let last = max(0, count &+ firstOffset)  // wraps around at worst, and then only the width is off
        return max(8, String(last, radix: offsetFormat == .decimal ? 10 : 16).count)
    }
}
