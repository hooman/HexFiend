/// The `dict` command: `dict(n)`.
extension TclInterpreter {
    func registerDictionaryCommands() {
        register("dict") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("dict subcommand ?arg ...?") }
            let name = words[1].string
            guard let command = Self.dictionaryCommands[name] else {
                throw .failure("unknown or ambiguous subcommand \"\(name)\"")
            }
            guard words.count >= command.minimum + 2 else { throw .usage("dict \(name) \(command.usage)") }
            return try command.run(tcl, Array(words.dropFirst(2)))
        }
    }

    private struct DictionaryCommand: Sendable {
        let minimum: Int
        let usage: String
        let run: @Sendable (TclInterpreter, [TclValue]) throws(Interruption) -> TclValue
    }

    private static let dictionaryCommands: [String: DictionaryCommand] = [
        "create": .init(minimum: 0, usage: "?key value ...?") { tcl, words throws(Interruption) in
            .dictionary(try tcl.dictionary(.list(words)))
        },
        "get": .init(minimum: 1, usage: "dictionary ?key ...?") { tcl, words throws(Interruption) in
            var value = words[0]
            for key in words.dropFirst() {
                guard let next = try tcl.dictionary(value)[key.string] else {
                    throw .failure("key \"\(key.string)\" not known in dictionary")
                }
                value = next
            }
            return value
        },
        "getdef": .init(minimum: 3, usage: "dictionary ?key ...? key default") { tcl, words throws(Interruption) in
            var value = words[0]
            for key in words[1..<(words.count - 1)] {
                guard let next = try tcl.dictionary(value)[key.string] else { return words[words.count - 1] }
                value = next
            }
            return value
        },
        "exists": .init(minimum: 2, usage: "dictionary key ?key ...?") { tcl, words throws(Interruption) in
            var value = words[0]
            for key in words.dropFirst() {
                // What is not a dictionary does not have the key. Tcl, too, answers no here instead of failing.
                guard let next = (try? tcl.dictionary(value))?[key.string] else { return TclValue(false) }
                value = next
            }
            return TclValue(true)
        },
        "size": .init(minimum: 1, usage: "dictionary") { tcl, words throws(Interruption) in
            TclValue(try tcl.dictionary(words[0]).count)
        },
        "keys": .init(minimum: 1, usage: "dictionary ?pattern?") { tcl, words throws(Interruption) in
            let pattern = words.count > 1 ? words[1].string : "*"
            return .list(
                try tcl.dictionary(words[0]).keys.filter { glob(pattern, matches: $0) }.map(TclValue.string))
        },
        "values": .init(minimum: 1, usage: "dictionary ?pattern?") { tcl, words throws(Interruption) in
            let pattern = words.count > 1 ? words[1].string : "*"
            let dictionary = try tcl.dictionary(words[0])
            return .list(dictionary.keys.compactMap { dictionary[$0] }.filter { glob(pattern, matches: $0.string) })
        },
        "set": .init(minimum: 3, usage: "dictVarName key ?key ...? value") { tcl, words throws(Interruption) in
            try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                guard dictionary.set(words[words.count - 1], at: words[1..<(words.count - 1)]) else {
                    throw .failure("missing value to go with key")
                }
            }
        },
        "unset": .init(minimum: 2, usage: "dictVarName key ?key ...?") { tcl, words throws(Interruption) in
            try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                guard dictionary.set(nil, at: words[1...]) else { throw .failure("missing value to go with key") }
            }
        },
        "incr": .init(minimum: 2, usage: "dictVarName key ?increment?") { tcl, words throws(Interruption) in
            let step = words.count > 2 ? try tcl.wholeNumber(words[2]) : 1
            return try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                let old = try tcl.wholeNumber(dictionary[words[1].string] ?? TclValue(0))
                dictionary[words[1].string] = try TclExpression.integer(.add, old, step)
            }
        },
        "append": .init(minimum: 2, usage: "dictVarName key ?value ...?") { tcl, words throws(Interruption) in
            try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                let old = dictionary[words[1].string]?.string ?? ""
                dictionary[words[1].string] = .string(old + words.dropFirst(2).map(\.string).joined())
            }
        },
        "lappend": .init(minimum: 2, usage: "dictVarName key ?value ...?") { tcl, words throws(Interruption) in
            try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                let old = try tcl.list(dictionary[words[1].string] ?? .empty)
                dictionary[words[1].string] = .list(old + words.dropFirst(2))
            }
        },
        "merge": .init(minimum: 0, usage: "?dictionary ...?") { tcl, words throws(Interruption) in
            var result = TclDictionary()
            for word in words {
                let next = try tcl.dictionary(word)
                for key in next.keys { result[key] = next[key] }
            }
            return .dictionary(result)
        },
        "remove": .init(minimum: 1, usage: "dictionary ?key ...?") { tcl, words throws(Interruption) in
            var result = try tcl.dictionary(words[0])
            for key in words.dropFirst() { result[key.string] = nil }
            return .dictionary(result)
        },
        "replace": .init(minimum: 1, usage: "dictionary ?key value ...?") { tcl, words throws(Interruption) in
            var result = try tcl.dictionary(words[0])
            let changes = try tcl.dictionary(.list(Array(words.dropFirst())))
            for key in changes.keys { result[key] = changes[key] }
            return .dictionary(result)
        },
        "for": .init(minimum: 3, usage: "{keyVarName valueVarName} dictionary script") {
            tcl, words throws(Interruption) in
            try tcl.call([.string("foreach"), words[0], .dictionary(try tcl.dictionary(words[1])), words[2]])
        },
        "with": .init(minimum: 2, usage: "dictVarName ?key ...? script") { tcl, words throws(Interruption) in
            let path = words[1..<(words.count - 1)]
            var inner = try tcl.get(words[0].string)
            for key in path { inner = try tcl.dictionary(inner)[key.string] ?? .empty }
            let keys = try tcl.dictionary(inner).keys
            for key in keys { try tcl.set(key, to: try tcl.dictionary(inner)[key] ?? .empty) }
            let result = try tcl.evaluate(words[words.count - 1])
            // Changes to the variables go back into the dictionary; variables that are gone take their keys along.
            _ = try tcl.changeDictionary(words[0]) { dictionary throws(Interruption) in
                for key in keys {
                    let value = tcl.exists(key) ? try tcl.get(key) : nil
                    guard dictionary.set(value, at: (Array(path) + [.string(key)])[...]) else {
                        throw .failure("missing value to go with key")
                    }
                }
            }
            return result
        },
    ]

    private func changeDictionary(
        _ name: TclValue, _ body: (inout TclDictionary) throws(Interruption) -> Void
    ) throws(Interruption) -> TclValue {
        try update(name.string, orCreate: .empty) { value throws(Interruption) in
            var dictionary = try self.dictionary(value)
            value = .empty  // so that `dictionary` can change in place
            // Also after an error: every `body` checks before it changes something, so this is still the old dictionary.
            defer { value = .dictionary(dictionary) }
            try body(&dictionary)
        }
    }
}
