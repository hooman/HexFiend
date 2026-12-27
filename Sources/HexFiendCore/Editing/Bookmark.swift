/// A labelled, coloured range that keeps its place as bytes are inserted and removed around it.
///
/// Persisted beside the file as JSON with the keys `start`, `end`, `label` and `tint`; changing those, or the names of the
/// colours, would lose what people have marked.
public struct Bookmark: Identifiable, Equatable, Codable, Sendable {
    /// The colours a bookmark can have; the view decides on the exact shade.
    public enum Tint: String, CaseIterable, Codable, Sendable {
        /// The colours, in the order they are handed out.
        case yellow, green, blue, purple, pink, orange
    }

    /// Distinguishes bookmarks that look the same. Not persisted: a fresh number is drawn on decoding.
    public let id: UInt64
    /// The marked bytes.
    public var range: Range<Int>
    /// What the user called it; may be empty.
    public var label: String
    /// Its colour.
    public var tint: Tint

    /// Creates a bookmark.
    public init(range: Range<Int>, label: String, tint: Tint = .yellow) {
        id = .random(in: .min ... .max)
        self.range = range
        self.label = label
        self.tint = tint
    }

    /// The bookmark after bytes in `replaced` became `newCount` other bytes, or `nil` if the edit swallowed it whole.
    func adjusted(forReplacing replaced: Range<Int>, withCount newCount: Int) -> Bookmark? {
        guard replaced.count != newCount || replaced.isEmpty else { return self }  // overwriting moves nothing
        let isSwallowed =
            !replaced.isEmpty && replaced.lowerBound <= range.lowerBound && replaced.upperBound >= range.upperBound
        guard !isSwallowed else { return nil }
        /// Positions past the edit shift; positions inside it move to its start.
        func moved(_ position: Int, isEnd: Bool) -> Int {
            // Inserting exactly at the start pushes the bookmark along; exactly at the end leaves it alone.
            if position < replaced.lowerBound || (isEnd && position == replaced.lowerBound) { return position }
            if position < replaced.upperBound { return isEnd ? replaced.lowerBound : replaced.lowerBound + newCount }
            return position - replaced.count + newCount
        }
        var result = self
        let start = moved(range.lowerBound, isEnd: false)
        result.range = start..<max(start, moved(range.upperBound, isEnd: true))
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case start, end, label, tint
    }

    /// Reads a bookmark, refusing one whose range is reversed or negative.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let start = try values.decode(Int.self, forKey: .start)
        let end = try values.decode(Int.self, forKey: .end)
        guard 0 <= start, start <= end else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: values, debugDescription: "The range is reversed.")
        }
        self.init(
            range: start..<end, label: try values.decode(String.self, forKey: .label),
            tint: try values.decode(Tint.self, forKey: .tint))
    }

    /// Writes a bookmark as its start, end, label and colour.
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(range.lowerBound, forKey: .start)
        try values.encode(range.upperBound, forKey: .end)
        try values.encode(label, forKey: .label)
        try values.encode(tint, forKey: .tint)
    }
}
