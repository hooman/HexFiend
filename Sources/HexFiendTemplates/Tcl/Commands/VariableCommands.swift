/// Commands that read and change variables and arrays.
extension TclInterpreter {
    func registerVariableCommands() {
        register("set") { tcl, words throws(Interruption) in
            try Self.require(words, 2...3, "set varName ?newValue?")
            return words.count == 2 ? try tcl.get(words[1].string) : try tcl.set(words[1].string, to: words[2])
        }
        register("unset") { tcl, words throws(Interruption) in
            var (names, isQuiet) = (words.dropFirst(), false)
            while let option = names.first?.string, option == "-nocomplain" || option == "--" {
                isQuiet = isQuiet || option == "-nocomplain"
                names.removeFirst()
            }
            for name in names where !tcl.unset(name.string) && !isQuiet {
                throw .failure("can't unset \"\(name.string)\": no such variable")
            }
            return .empty
        }
        register("incr") { tcl, words throws(Interruption) in
            try Self.require(words, 2...3, "incr varName ?increment?")
            let step = words.count > 2 ? try tcl.wholeNumber(words[2]) : 1
            return try tcl.update(words[1].string, orCreate: TclValue(0)) { value throws(Interruption) in
                value = try TclExpression.integer(.add, try tcl.wholeNumber(value), step)
            }
        }
        register("append") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("append varName ?value ...?") }
            return try tcl.update(words[1].string, orCreate: .empty) { value throws(Interruption) in
                var text = value.string
                value = .empty
                for word in words.dropFirst(2) { text += word.string }
                value = .string(text)
            }
        }
        register("lappend") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("lappend varName ?value ...?") }
            return try tcl.update(words[1].string, orCreate: .empty) { value throws(Interruption) in
                let depth = value.depth
                let items = try tcl.list(value)
                value = .empty  // so that `items` is the only one left and can grow in place
                value = .appending(words.dropFirst(2), to: consume items, depth: depth)
            }
        }
        register("global") { tcl, words throws(Interruption) in
            for name in words.dropFirst() { try tcl.link(name.string, to: name.string, in: 0) }
            return .empty
        }
        register("variable") { tcl, words throws(Interruption) in
            // In a procedure, this makes a namespace's variable visible; in the namespace itself it sets it.
            for index in stride(from: 1, to: words.count, by: 2) {
                let name = words[index].string
                let namespace = tcl.frames[tcl.frames.count - 1].namespace
                let full = name.contains("::") || namespace.isEmpty ? name : "::\(namespace)::\(name)"
                let local = full.range(ofLast: "::").map { String(full[$0.upperBound...]) } ?? full
                if let variable = tcl.variable(full, creating: true) {
                    tcl.frames[tcl.frames.count - 1].variables[local] = variable
                }
                if index + 1 < words.count { try tcl.set(local, to: words[index + 1]) }
            }
            return .empty
        }
        register("upvar") { tcl, words throws(Interruption) in
            // An even number of names means that there is no level in front of them.
            let hasLevel = words.count.isMultiple(of: 2)
            guard words.count >= 3 else { throw .usage("upvar ?level? otherVar localVar ?otherVar localVar ...?") }
            guard let level = hasLevel ? tcl.level(words[1]) : .above(1) else {
                throw .failure("bad level \"\(words[1].string)\"")
            }
            let frame = try tcl.frameIndex(level, words[1])
            for index in stride(from: hasLevel ? 2 : 1, to: words.count, by: 2) {
                try tcl.link(words[index + 1].string, to: words[index].string, in: frame)
            }
            return .empty
        }
        register("array") { tcl, words throws(Interruption) in try tcl.runArray(words) }
    }

    func wholeNumber(_ value: TclValue) throws(Interruption) -> Int128 {
        guard let number = value.integer else { throw .failure("expected integer but got \"\(value.string)\"") }
        return number
    }

    private func runArray(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count > 2 else { throw .usage("array subcommand arrayName ?arg ...?") }
        let name = words[2].string
        let values: [String: TclValue]? =
            if case .array(let values)? = variable(name, creating: false)?.storage { values } else { nil }
        let pattern = words.count > 3 ? words[3].string : "*"
        let keys = (values ?? [:]).keys.filter { Self.glob(pattern, matches: $0) }.sorted()
        switch words[1].string {
        case "exists": return TclValue(values != nil)
        case "size": return TclValue(values?.count ?? 0)
        case "names": return .list(keys.map(TclValue.string))
        case "get": return .list(keys.flatMap { [.string($0), values?[$0] ?? .empty] })
        case "unset":
            for key in keys { _ = unset("\(name)(\(key))") }
            return .empty
        case "set":
            try Self.require(words, 4...4, "array set arrayName list")
            guard let pairs = words[3].dictionary else { throw .failure("list must have an even number of elements") }
            var merged = values ?? [:]
            for key in pairs.keys { merged[key] = pairs[key] }
            variable(name, creating: true)?.storage = .array(merged)
            return .empty
        case let name: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
        }
    }
}
