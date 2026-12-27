/// Commands that work on lists.
///
/// An index in a script can be any number. ``index(_:count:)`` makes an `Int` of it, and whoever uses that as an index
/// brings it into range before calculating with it.
extension TclInterpreter {
    func registerListCommands() {
        register("list") { _, words throws(Interruption) in .list(Array(words.dropFirst())) }
        register("llength") { tcl, words throws(Interruption) in
            try Self.require(words, 2...2, "llength list")
            return TclValue(try tcl.list(words[1]).count)
        }
        register("lindex") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("lindex list ?index ...?") }
            let path = words.count == 3 ? try tcl.list(words[2]) : Array(words.dropFirst(2))
            var value = words[1]
            for step in path {
                let items = try tcl.list(value)
                let index = try tcl.index(step, count: items.count)
                guard items.indices.contains(index) else { return .empty }
                value = items[index]
            }
            return value
        }
        register("lrange") { tcl, words throws(Interruption) in
            try Self.require(words, 4...4, "lrange list first last")
            let items = try tcl.list(words[1])
            return .list(Array(items[try tcl.range(words[2], words[3], count: items.count)]))
        }
        register("lassign") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("lassign list ?varName ...?") }
            var items = try tcl.list(words[1])[...]
            for name in words.dropFirst(2) { try tcl.set(name.string, to: items.popFirst() ?? .empty) }
            return .list(Array(items))
        }
        register("lreverse") { tcl, words throws(Interruption) in
            try Self.require(words, 2...2, "lreverse list")
            return .list(try tcl.list(words[1]).reversed())
        }
        register("lrepeat") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("lrepeat count ?value ...?") }
            let count = try tcl.integer(words[1])
            guard (0...1 << 24).contains(count), count * (words.count - 2) <= 1 << 24 else {
                throw .failure("bad count \"\(count)\"")
            }
            return .list((0..<count).flatMap { _ in words.dropFirst(2) })
        }
        register("linsert") { tcl, words throws(Interruption) in
            guard words.count >= 3 else { throw .usage("linsert list index ?element ...?") }
            var items = try tcl.list(words[1])
            // Here, unlike anywhere else, `end` is the place after the last item.
            let index = try tcl.index(words[2], count: items.count + 1)
            items.insert(contentsOf: words.dropFirst(3), at: min(max(index, 0), items.count))
            return .list(items)
        }
        register("lreplace") { tcl, words throws(Interruption) in
            guard words.count >= 4 else { throw .usage("lreplace list first last ?element ...?") }
            var items = try tcl.list(words[1])
            let first = min(max(try tcl.index(words[2], count: items.count), 0), items.count)
            let last = min(try tcl.index(words[3], count: items.count), items.count - 1)
            let end = max(last + 1, first)
            items.replaceSubrange(first..<end, with: words.dropFirst(4))
            return .list(items)
        }
        register("lset") { tcl, words throws(Interruption) in
            guard words.count >= 3 else { throw .usage("lset listVar ?index? ?index ...? value") }
            let path = words.count == 4 ? try tcl.list(words[2]) : Array(words[2..<(words.count - 1)])
            guard path.count <= TclValue.depthLimit else { throw .failure("the list is nested too deeply") }
            return try tcl.update(words[1].string, orCreate: nil) { value throws(Interruption) in
                value = try tcl.replacing(path[...], in: value, with: words[words.count - 1])
            }
        }
        register("concat") { _, words throws(Interruption) in Self.concatenated(words.dropFirst()) }
        register("join") { tcl, words throws(Interruption) in
            try Self.require(words, 2...3, "join list ?joinString?")
            let separator = words.count > 2 ? words[2].string : " "
            return .string(try tcl.list(words[1]).map(\.string).joined(separator: separator))
        }
        register("split") { _, words throws(Interruption) in
            try Self.require(words, 2...3, "split string ?splitChars?")
            let text = words[1].string.unicodeScalars
            guard !text.isEmpty else { return .list([]) }
            let separators = Set((words.count > 2 ? words[2].string : " \n\t\r").unicodeScalars)
            if separators.isEmpty { return .list(text.map { .string(String($0)) }) }
            let parts = text.split(omittingEmptySubsequences: false, whereSeparator: separators.contains)
            return .list(parts.map { .string(String($0)) })
        }
        register("lsearch") { tcl, words throws(Interruption) in try tcl.runSearch(words) }
        register("lsort") { tcl, words throws(Interruption) in try tcl.runSort(words) }
    }

    // MARK: Indices

    /// Reads an index: `3`, `end`, `end-1`, `2+1`. One too large or too small for an `Int` becomes the largest or smallest,
    /// which is out of range for any list just the same.
    func index(_ value: TclValue, count: Int) throws(Interruption) -> Int {
        if let number = value.integer { return Int(clamping: number) }
        let text = value.string
        let mark = text.dropFirst().firstIndex { $0 == "+" || $0 == "-" } ?? text.endIndex
        let base = text[..<mark] == "end" ? count - 1 : Int(text[..<mark])
        let offset = mark == text.endIndex ? 0 : Int(text[mark...])
        guard let base, let offset else {
            throw .failure("bad index \"\(text)\": must be integer?[+-]integer? or end?[+-]integer?")
        }
        let (result, overflow) = base.addingReportingOverflow(offset)
        return overflow ? -1 : result
    }

    /// The items from one index through another, as far as they exist.
    func range(_ first: TclValue, _ last: TclValue, count: Int) throws(Interruption) -> Range<Int> {
        let start = max(try index(first, count: count), 0)
        let end = min(try index(last, count: count), count - 1)
        return start <= end ? start..<end + 1 : 0..<0
    }

    private func replacing(
        _ path: ArraySlice<TclValue>, in value: TclValue, with new: TclValue
    ) throws(Interruption) -> TclValue {
        guard let first = path.first else { return new }
        var items = try list(value)
        let position = try index(first, count: items.count)
        guard (0...items.count).contains(position) else { throw .failure("list index out of range") }
        if position == items.count { items.append(.empty) }
        items[position] = try replacing(path.dropFirst(), in: items[position], with: new)
        return .list(items)
    }

    // MARK: Searching and sorting

    private func runSearch(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count >= 3 else { throw .usage("lsearch ?-option value ...? list pattern") }
        var (style, options, path, start) = ("-glob", Set<String>(), [TclValue](), 0)
        var position = 1
        while position < words.count - 2 {
            let option = words[position].string
            position += 1
            switch option {
            case "-exact", "-glob", "-regexp": style = option
            case "-integer", "-real": options.insert(option)
            case "-inline", "-all", "-not", "-nocase": options.insert(option)
            case "-ascii", "-sorted": break  // the first is the default, and the second only a hint to make it faster
            case "-index", "-start":
                if option == "-index" { path = try list(words[position]) } else { start = try integer(words[position]) }
                position += 1
            default: throw .failure("bad option \"\(option)\"")
            }
        }
        let items = try list(words[words.count - 2])
        let pattern = words[words.count - 1]
        var found: [TclValue] = []
        for index in items.indices where index >= start {
            let candidate = try element(items[index], at: path)
            var isMatch: Bool
            if options.contains("-integer") || options.contains("-real") {
                isMatch = candidate.number?.doubleValue == pattern.number?.doubleValue
            } else {
                isMatch = try matches(
                    candidate.string, pattern.string, style: style, ignoresCase: options.contains("-nocase"))
            }
            if options.contains("-not") { isMatch.toggle() }
            guard isMatch else { continue }
            let result = options.contains("-inline") ? items[index] : TclValue(index)
            guard options.contains("-all") else { return result }
            found.append(result)
        }
        if options.contains("-all") { return .list(found) }
        return options.contains("-inline") ? .empty : TclValue(-1)
    }

    private func element(_ value: TclValue, at path: [TclValue]) throws(Interruption) -> TclValue {
        var value = value
        for step in path {
            let items = try list(value)
            let position = try index(step, count: items.count)
            guard items.indices.contains(position) else {
                throw .failure("element \(step.string) missing from sublist \"\(value.string)\"")
            }
            value = items[position]
        }
        return value
    }

    private func runSort(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count >= 2 else { throw .usage("lsort ?-option value ...? list") }
        var (options, command, path) = (Set<String>(), TclValue?.none, [TclValue]())
        var position = 1
        while position < words.count - 1 {
            let option = words[position].string
            position += 1
            switch option {
            case "-command", "-index":
                if option == "-index" { path = try list(words[position]) } else { command = words[position] }
                position += 1
            case "-integer", "-real", "-decreasing", "-unique", "-nocase": options.insert(option)
            case "-ascii", "-increasing": break  // the defaults
            default: throw .failure("bad option \"\(option)\"")
            }
        }
        let isNumeric = options.contains("-integer") || options.contains("-real")
        let sign = options.contains("-decreasing") ? -1 : 1
        var keyed: [(key: TclValue, item: TclValue)] = []
        for item in try list(words[words.count - 1]) {
            var key = try element(item, at: path)
            if isNumeric {
                guard let number = key.number else { throw .failure("expected number but got \"\(key.string)\"") }
                key = number
            }
            if options.contains("-nocase") { key = .string(key.string.lowercased()) }
            keyed.append((key, item))
        }
        func compare(_ a: TclValue, _ b: TclValue) throws(Interruption) -> Int {
            if let command {
                return try integer(evaluate(.list(try list(command) + [a, b]))).signum()
            }
            if isNumeric {
                if case .integer(let a) = a, case .integer(let b) = b { return a < b ? -1 : a > b ? 1 : 0 }
                return a.doubleValue < b.doubleValue ? -1 : a.doubleValue > b.doubleValue ? 1 : 0
            }
            return a.string < b.string ? -1 : a.string == b.string ? 0 : 1
        }
        var sorted = try Self.mergeSorted(keyed) { a, b throws(Interruption) in try compare(a.key, b.key) * sign }
        if options.contains("-unique") {
            // Of items that compare the same, the last one stays.
            var kept: [(key: TclValue, item: TclValue)] = []
            for entry in sorted {
                if let last = kept.last, try compare(last.key, entry.key) == 0 { kept.removeLast() }
                kept.append(entry)
            }
            sorted = kept
        }
        return .list(sorted.map(\.item))
    }

    /// A stable sort whose comparison may fail. The standard library's cannot carry a typed error through.
    private static func mergeSorted<Item>(
        _ items: [Item], _ compare: (Item, Item) throws(Interruption) -> Int
    ) throws(Interruption) -> [Item] {
        guard items.count > 1 else { return items }
        let half = items.count / 2
        let left = try mergeSorted(Array(items[..<half]), compare)
        let right = try mergeSorted(Array(items[half...]), compare)
        var (i, j) = (0, 0)
        var result: [Item] = []
        result.reserveCapacity(items.count)
        while i < left.count, j < right.count {
            if try compare(left[i], right[j]) <= 0 {
                result.append(left[i])
                i += 1
            } else {
                result.append(right[j])
                j += 1
            }
        }
        return result + left[i...] + right[j...]
    }
}
