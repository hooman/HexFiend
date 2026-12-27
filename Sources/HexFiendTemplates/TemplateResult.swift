public import HexFiendCore

/// One entry of what a template found: a field with a value, or a section with entries of its own.
public struct TemplateNode: Identifiable, Sendable {
    /// Unique within one result; entries are numbered in the order in which they were made.
    public let id: Int
    /// What the template calls this entry.
    public internal(set) var label: String
    /// The value to show. Sections usually have none.
    public internal(set) var value: String
    /// The bytes it stands for; empty if it stands for none.
    public internal(set) var range: Range<Int>
    /// The entries inside, for a section.
    public internal(set) var children: [TemplateNode] = []
    /// Whether this is a section, even one with nothing in it.
    public let isSection: Bool
    /// Whether the template asks to show this section closed at first.
    public internal(set) var isCollapsed = false
    /// The colour the template asks for.
    public internal(set) var tint: Bookmark.Tint?

    /// The smallest entry around a byte, together with the sections it is in, outermost first.
    public func path(to offset: Int) -> [TemplateNode] {
        guard range.contains(offset) || isSection && id == 0 else { return [] }
        // Entries may overlap. The smallest one says the most; of equals, the first.
        let inner = children.map { $0.path(to: offset) }.filter { !$0.isEmpty }
            .min { ($0.last?.range.count ?? 0) < ($1.last?.range.count ?? 0) }
        return id == 0 ? inner ?? [] : [self] + (inner ?? [])
    }

    /// The entry and everything in it as indented text, one entry per line.
    public func text(indent: Int = 0) -> String {
        let line = String(repeating: "  ", count: indent) + (value.isEmpty ? label : "\(label): \(value)")
        return ([line] + children.map { $0.text(indent: indent + 1) }).joined(separator: "\n")
    }
}

/// What came of applying a template.
public struct TemplateResult: Sendable {
    /// A section around everything the template found. Its own label is empty.
    ///
    /// If the template failed, this is what it found until then, which often shows where a file is damaged.
    public let root: TemplateNode
    /// Why the template stopped early, or `nil` if it did not.
    public let problem: Problem?
    /// The lines that the template printed with `puts`.
    public let log: [String]

    /// Why a template stopped early.
    public struct Problem: Error, Sendable, Equatable {
        /// What went wrong, in one sentence.
        public let message: String
        /// The message and the commands that were running, innermost first; for whoever fixes the template.
        public let trace: String
        /// Whether a `requires` command found that the template is for a different kind of file.
        public let isNotApplicable: Bool
    }

    /// Everything the template found as indented text.
    public var text: String { root.children.map { $0.text() }.joined(separator: "\n") }
}
