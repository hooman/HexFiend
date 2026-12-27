internal import AppKit

/// Colours that say something about the value of a byte before you have read it.
///
/// The raw values are stored with a ``HexStyle`` and therefore do not change.
public enum ByteColors: String, CaseIterable, Codable, Sendable, Identifiable {
    /// All bytes look the same.
    case none
    /// By kind: text, white space, control characters and everything above ASCII.
    case kind
    /// By value, around the colour wheel. Tables and repetition turn into stripes.
    case spectrum
    /// By value, from cold to hot.
    case temperature

    /// The scheme itself, for use in lists.
    public var id: Self { self }

    /// The colours in use, 17 at most. The first is for bytes that have none of their own.
    @MainActor var palette: [NSColor] {
        switch self {
        case .none: [.labelColor]
        case .kind: [.labelColor, .systemTeal, .systemGreen, .systemPurple, .systemOrange]
        case .spectrum: [.labelColor] + (0..<16).map { Self.adaptive(hue: Double($0) / 16) }
        case .temperature: [.labelColor] + (0..<16).map { Self.adaptive(hue: 0.66 * (1 - Double($0) / 15)) }
        }
    }

    /// The place in ``palette`` of the colour for a byte.
    func index(of byte: UInt8) -> Int {
        switch self {
        case .none: 0
        case .kind:
            switch byte {
            case 0x21...0x7E: 1
            case 0x20, 0x09...0x0D: 2
            case 0x00...0x1F, 0x7F: 3
            default: 4
            }
        case .spectrum, .temperature: 1 + Int(byte >> 4)
        }
    }

    /// A colour that is dark enough on white and light enough on black.
    @MainActor private static func adaptive(hue: Double) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hue: hue, saturation: isDark ? 0.55 : 0.9, brightness: isDark ? 1 : 0.62, alpha: 1)
        }
    }
}
