public import AppKit

/// Ranges that share a meaning and a colour, such as all matches of a search.
///
/// A view can have several of these, one on top of the other. Each may hold millions of ranges: only those on screen are
/// looked at.
public struct Highlights {
    /// How to mark the ranges. Each look can be told from the others without seeing its colour.
    public enum Look: Sendable {
        /// Fill the background.
        case background
        /// Draw a line under the bytes.
        case underline
        /// Draw dots under the bytes.
        case dottedUnderline
        /// Point at the place before the first byte of each range, as if to say that something is missing there. The ranges may be
        /// empty.
        case gap
    }

    /// The ranges, in order and without overlaps.
    public let ranges: [Range<Int>]
    /// The colour behind the bytes, or that of the lines.
    public var color: NSColor
    /// How the ranges are marked.
    public var look: Look

    /// Creates highlights.
    ///
    /// - Parameters:
    ///   - ranges: The ranges to mark, sorted and without overlaps. Nobody checks; if they are not, some do not show.
    ///   - color: The colour. Behind the bytes, it should let the text show through.
    ///   - look: How to mark the ranges.
    public init(_ ranges: [Range<Int>], color: NSColor, look: Look = .background) {
        self.ranges = ranges
        self.color = color
        self.look = look
    }

    /// The ranges that touch a part of the document, and the empty ones at its ends.
    func ranges(touching part: Range<Int>) -> ArraySlice<Range<Int>> {
        let first = ranges.partitionPoint { $0.upperBound < part.lowerBound + ($0.isEmpty ? 0 : 1) }
        let end = ranges.partitionPoint { $0.lowerBound < part.upperBound + ($0.isEmpty ? 1 : 0) }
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
