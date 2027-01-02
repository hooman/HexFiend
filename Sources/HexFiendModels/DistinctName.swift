public import HexFiendCore

/// A name for something new that nothing else has: the wanted one, or that with a number from the second on.
///
/// “Bookmark”, “Bookmark 2”, “Bookmark 3”. The first free number counts, as for untitled windows on the Mac. So a number comes back
/// when its owner is gone or has another name.
///
/// - Parameters:
///   - wanted: The name without a number.
///   - others: The names that are taken.
///   - first: The number to begin with, for something that has one anyway.
public nonisolated func distinctName(
    _ wanted: String, among others: some Sequence<String>, from first: Int = 1
) -> String {
    let taken = Set(others)
    guard first > 1 || taken.contains(wanted) else { return wanted }
    // Ends after one step for each of the others at the latest.
    var number = max(first, 2)
    while taken.contains("\(wanted) \(number)") { number += 1 }
    return "\(wanted) \(number)"
}

extension HexEditor {
    /// A name for a new bookmark that can be told from the others.
    ///
    /// Without a wish, the name has the number that the bookmark gets and shows, so “Bookmark 2” is number 2. Only if somebody has
    /// given that name to another one, the next free name counts.
    ///
    /// - Parameters:
    ///   - wanted: What to call it if it were the only one; may be empty.
    ///   - usual: What the list shows for a bookmark without a name. Those count as having this one.
    public func newBookmarkName(_ wanted: String = "", usual: String) -> String {
        func shown(_ name: String) -> String { name.isEmpty ? usual : name }
        return distinctName(
            shown(wanted), among: bookmarks.map { shown($0.label) }, from: wanted.isEmpty ? nextBookmarkNumber : 1)
    }
}
