// What a document is to somebody who moves around in it: places, and the distances between them.
//
// Nothing here knows about bytes in memory, files or windows. The other modules turn plain numbers into these types where the
// numbers come in, and back where they go out, so that no rule has to be worked out from offsets again.

/// A number of bytes, such as the distance between two places. Negative toward the start.
///
/// Lengths can be added to each other. Two gaps cannot, because that has no meaning.
///
/// - Invariant: The distance from one gap to another leads from the first to the second.
///   Test: `distances lead from gap to gap`.
public struct Length: Comparable, Sendable, ExpressibleByIntegerLiteral {
    /// The plain number, for whoever stores or shows it.
    ///
    /// It has 64 bits everywhere. In a browser an `Int` has 32, and files are longer than that.
    public let bytes: Int64

    /// Takes a number from outside.
    public init(_ bytes: Int64) { self.bytes = bytes }

    /// Takes a count from the standard library.
    public init(_ count: Int) { self.init(Int64(count)) }

    /// So that `1` can stand for one byte.
    public init(integerLiteral bytes: Int64) { self.init(bytes) }

    /// Whether `a` is less than `b`; any negative length is less than zero.
    public static func < (a: Length, b: Length) -> Bool { a.bytes < b.bytes }

    /// Both lengths, one after the other.
    public static func + (a: Length, b: Length) -> Length { Length(a.bytes + b.bytes) }

    /// What is left of `a` without `b`.
    public static func - (a: Length, b: Length) -> Length { Length(a.bytes - b.bytes) }

    /// What is left of `a` after as many whole `b` as fit in it.
    public static func % (a: Length, b: Length) -> Length { Length(a.bytes % b.bytes) }

    /// How many whole `b` fit in `a`. A plain number: a length divided by a length has no unit.
    public static func / (a: Length, b: Length) -> Int64 { a.bytes / b.bytes }

    /// The length so many times, such as a number of lines.
    public static func * (a: Length, times: some BinaryInteger) -> Length { Length(a.bytes * Int64(times)) }
}

/// A place between two bytes, where a caret can stand. A document of 3 bytes has 4 of them: |a|b|c|
///
/// - Invariant: It lies in its document, never before the start or past the end. Test: `every gap is in the document`.
public struct Gap: Comparable, Sendable {
    /// How far it is from the start.
    public let offset: Length
    /// The document it is in.
    public let extent: Extent

    fileprivate init(_ offset: Length, in extent: Extent) {
        self.offset = offset
        self.extent = extent
    }

    /// Whether `a` comes before `b`.
    public static func < (a: Gap, b: Gap) -> Bool { a.offset < b.offset }

    /// How far `a` is after `b`.
    public static func - (a: Gap, b: Gap) -> Length { a.offset - b.offset }

    /// The gap this far away; the start or the end if that is too far. Any length will do, however large.
    public func moved(by length: Length) -> Gap {
        let (back, ahead) = (0 - offset, extent.length - offset)
        return Gap(offset + min(max(length, back), ahead), in: extent)
    }
}

/// Everything from one gap to another. May be empty.
///
/// - Invariant: The start is never after the end. Test: `a stretch has its start first`.
public struct Stretch: Equatable, Sendable {
    /// The gap before the first byte.
    public let start: Gap
    /// The gap after the last byte.
    public let end: Gap

    /// Takes the two gaps in either order.
    public init(_ a: Gap, _ b: Gap) { (start, end) = (min(a, b), max(a, b)) }

    /// How many bytes are in it. Never negative.
    public var length: Length { end - start }
    /// Whether there is no byte in it.
    public var isEmpty: Bool { start == end }
}

/// How long a document is: the only source of gaps, and so the only place where an offset is checked.
///
/// - Invariant: It is never negative. Test: `every gap is in the document`.
public struct Extent: Equatable, Sendable {
    /// From the start to the end.
    public let length: Length

    /// Takes a length that is counted, not claimed; a negative one becomes zero.
    public init(_ length: Length) { self.length = max(length, 0) }

    /// The gap before the first byte.
    public var start: Gap { Gap(0, in: self) }
    /// The gap after the last byte.
    public var end: Gap { Gap(length, in: self) }

    /// The gap at an offset, or `nil` if there is none.
    public func gap(at offset: Length) -> Gap? { offset >= 0 && offset <= length ? Gap(offset, in: self) : nil }

    /// The gap at an offset, or the nearest one if there is none.
    public func gap(near offset: Length) -> Gap { start.moved(by: offset) }
}
