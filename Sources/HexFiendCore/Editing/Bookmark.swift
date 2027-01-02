internal import HexFiendDomain

/// A labelled, numbered, coloured range that keeps its place as bytes are inserted and removed around it.
///
/// Persisted beside the file as JSON with the keys `start`, `end`, `label`, `tint` and `number`; changing those, or the names of
/// the colours, would lose what people have marked.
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
    /// What tells it from the others without its colour: from 1, and different for each bookmark in an editor.
    ///
    /// It stays the same for as long as the bookmark exists. The editor gives it, so it is 0 before that.
    public internal(set) var number = 0

    /// The highest number that is read from a file. A flag has no room for more digits.
    static let highestNumber = 9999

    /// Creates a bookmark.
    public init(range: Range<Int>, label: String, tint: Tint = .yellow) {
        id = .random(in: .min ... .max)
        self.range = range
        self.label = label
        self.tint = tint
    }

    /// The marked bytes in a document, or `nil` if they are not all in it.
    func stretch(in extent: Extent) -> Stretch? {
        guard let start = extent.gap(at: Length(range.lowerBound)), let end = extent.gap(at: Length(range.upperBound))
        else { return nil }
        return Stretch(start, end)
    }

    /// The bookmark after an edit, or `nil` if there is nothing left of it.
    func moved(by edit: Edit) -> Bookmark? {
        guard let now = stretch(in: edit.old.start.extent).flatMap(edit.moved) else { return nil }
        var result = self
        result.range = Range(now)
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case start, end, label, tint, number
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
        // Missing in files from before there were numbers. The editor gives one then, and also if this one is taken.
        if let stored = try? values.decode(Int.self, forKey: .number), (1...Self.highestNumber).contains(stored) {
            number = stored
        }
    }

    /// Writes a bookmark as its start, end, label, colour and number.
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(range.lowerBound, forKey: .start)
        try values.encode(range.upperBound, forKey: .end)
        try values.encode(label, forKey: .label)
        try values.encode(tint, forKey: .tint)
        try values.encode(number, forKey: .number)
    }
}

extension [Bookmark] {
    /// The first number that no bookmark has.
    var freeNumber: Int {
        let taken = Set(map(\.number))
        // Ends after one step for each bookmark at the latest.
        var number = 1
        while taken.contains(number) { number += 1 }
        return number
    }

    /// The same bookmarks, each with a number of its own. Who has one keeps it; if two have the same, the first does.
    func numbered() -> Self {
        var taken: Set<Int> = [0]
        var result = self
        for index in indices where !taken.insert(self[index].number).inserted { result[index].number = 0 }
        var next = 1
        for index in indices where result[index].number == 0 {
            while taken.contains(next) { next += 1 }
            taken.insert(next)
            result[index].number = next
        }
        return result
    }
}
