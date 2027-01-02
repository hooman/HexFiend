internal import Foundation
public import HexFiendCore

/// What a list of bookmarks is sorted by.
///
/// The raw values are in people's preferences files and do not change.
public nonisolated enum BookmarkOrder: String, CaseIterable, Sendable {
    /// Where they are in the file.
    case offset
    /// The number on the flag. This is the order in which they were made, as long as none was removed.
    case number
    /// What they are called, as people expect it: “Bookmark 2” comes before “Bookmark 10”, and capitals make no difference.
    case name

    /// Sorts some bookmarks. Those that are alike in this order are sorted by offset and then by number, so each one has its
    /// place, and keeps it.
    ///
    /// - Parameter usual: What the list shows for a bookmark without a name.
    public func sorted(_ bookmarks: [Bookmark], usual: String) -> [Bookmark] {
        func isBefore(_ one: Bookmark, _ other: Bookmark) -> Bool {
            (one.range.lowerBound, one.number) < (other.range.lowerBound, other.number)
        }
        switch self {
        case .offset: return bookmarks.sorted(by: isBefore)
        case .number: return bookmarks.sorted { $0.number < $1.number }
        case .name:
            func shown(_ bookmark: Bookmark) -> String { bookmark.label.isEmpty ? usual : bookmark.label }
            return bookmarks.sorted { one, other in
                switch shown(one).localizedStandardCompare(shown(other)) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: isBefore(one, other)
                }
            }
        }
    }
}
