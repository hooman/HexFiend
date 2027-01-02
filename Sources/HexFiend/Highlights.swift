public import AppKit

/// Ranges that share a meaning and a colour, such as all matches of a search.
///
/// A view can have several of these, one on top of the other. Each may hold millions of ranges: only those on screen are
/// looked at.
public struct Highlights {
    /// The ranges, in order and without overlaps.
    public let ranges: [Range<Int>]
    /// The colour behind the bytes.
    public var color: NSColor
    /// Whether to draw a line under the bytes rather than fill their background.
    public var isUnderline: Bool

    /// Creates highlights.
    ///
    /// - Parameters:
    ///   - ranges: The ranges to mark, sorted and without overlaps. Nobody checks; if they are not, some do not show.
    ///   - color: The colour behind the bytes. It should let the text show through.
    ///   - isUnderline: Whether to draw a line instead.
    public init(_ ranges: [Range<Int>], color: NSColor, isUnderline: Bool = false) {
        self.ranges = ranges
        self.color = color
        self.isUnderline = isUnderline
    }

    /// The ranges that touch a part of the document.
    func ranges(touching part: Range<Int>) -> ArraySlice<Range<Int>> {
        let first = ranges.partitionPoint { $0.upperBound <= part.lowerBound }
        let end = ranges.partitionPoint { $0.lowerBound < part.upperBound }
        return first < end ? ranges[first..<end] : []
    }
}

extension Array {
    /// The number of elements at the start for which a condition holds, if it holds for none after the first failure.
    fileprivate func partitionPoint(_ condition: (Element) -> Bool) -> Int {
        var (low, high) = (0, count)
        while low < high {
            let middle = (low + high) / 2
            if condition(self[middle]) { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

extension Bookmark.Tint {
    /// The colour on screen.
    public var color: NSColor {
        switch self {
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .orange: .systemOrange
        }
    }

    /// Black or white, whichever is easier to read on ``color``. One of the two always has a contrast of 4.5 to 1 or more.
    public var textColor: NSColor {
        NSColor(name: nil) { appearance in
            var background: NSColor?
            appearance.performAsCurrentDrawingAppearance { background = color.usingColorSpace(.sRGB) }
            return (background?.luminance ?? 1) > 0.179 ? .black : .white
        }
    }
}

extension NSColor {
    /// How bright a colour in sRGB is for the eye, from 0 to 1, as WCAG 2.2 defines it.
    var luminance: CGFloat {
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(redComponent) + 0.7152 * linear(greenComponent) + 0.0722 * linear(blueComponent)
    }
}
