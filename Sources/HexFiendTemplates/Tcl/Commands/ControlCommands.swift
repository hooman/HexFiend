/// Commands that decide what runs, and in what order. Here, too, are the commands that are missing on purpose.
extension TclInterpreter {
    func registerStandardCommands() {
        registerControlCommands()
        registerVariableCommands()
        registerListCommands()
        registerDictionaryCommands()
        registerStringCommands()
        registerFormatCommands()
        registerClockCommands()
        for name in ["cd", "exec", "exit", "fconfigure", "file", "glob", "open", "pwd", "socket", "source", "load"] {
            register(name) { _, _ throws(Interruption) in
                throw .failure("\"\(name)\" is not available: templates cannot reach outside the document")
            }
        }
    }

    private func registerControlCommands() {
        register("if") { tcl, words throws(Interruption) in try tcl.runIf(words) }
        register("expr") { tcl, words throws(Interruption) in
            guard words.count > 1 else { throw .usage("expr arg ?arg ...?") }
            let text = words.count == 2 ? words[1].string : words[1...].map(\.string).joined(separator: " ")
            let value = try tcl.expression(text).evaluate(in: tcl)
            return value.number ?? value
        }
        register("while") { tcl, words throws(Interruption) in
            try Self.require(words, 3...3, "while test command")
            let condition = try tcl.expression(words[1].string)
            while try condition.isTrue(in: tcl) {
                guard try tcl.runBody(words[2]) else { break }
            }
            return .empty
        }
        register("for") { tcl, words throws(Interruption) in
            try Self.require(words, 5...5, "for start test next command")
            try tcl.evaluate(words[1])
            let condition = try tcl.expression(words[2].string)
            while try condition.isTrue(in: tcl) {
                guard try tcl.runBody(words[4]) else { break }
                try tcl.evaluate(words[3])
            }
            return .empty
        }
        register("foreach") { tcl, words throws(Interruption) in
            try tcl.forEach(words) { body throws(Interruption) in try tcl.runBody(body) }
            return .empty
        }
        register("lmap") { tcl, words throws(Interruption) in
            var results: [TclValue] = []
            try tcl.forEach(words) { body throws(Interruption) in
                try Self.untilBreak { () throws(Interruption) in results.append(try tcl.evaluate(body)) }
            }
            return .list(results)
        }
        register("switch") { tcl, words throws(Interruption) in try tcl.runSwitch(words) }
        register("break") { _, _ throws(Interruption) in throw .brokeOff }
        register("continue") { _, _ throws(Interruption) in throw .continued }
        register("return") { tcl, words throws(Interruption) in try tcl.runReturn(words) }
        register("error") { tcl, words throws(Interruption) in
            try Self.require(words, 2...4, "error message ?errorInfo? ?errorCode?")
            throw .failure(words[1].string)
        }
        register("throw") { _, words throws(Interruption) in
            try Self.require(words, 3...3, "throw type message")
            throw .failure(words[2].string)
        }
        register("catch") { tcl, words throws(Interruption) in try tcl.runCatch(words) }
        register("try") { tcl, words throws(Interruption) in try tcl.runTry(words) }
        register("eval") { tcl, words throws(Interruption) in
            guard words.count > 1 else { throw .usage("eval arg ?arg ...?") }
            return try tcl.evaluate(Self.concatenated(words[1...]))
        }
        register("uplevel") { tcl, words throws(Interruption) in
            guard words.count > 1 else { throw .usage("uplevel ?level? command ?arg ...?") }
            let level = words.count > 2 ? tcl.level(words[1]) : nil
            let script = Self.concatenated(words[(level == nil ? 1 : 2)...])
            return try tcl.evaluate(script, atLevel: try tcl.frameIndex(level ?? .above(1), words[1]))
        }
        register("proc") { tcl, words throws(Interruption) in
            try Self.require(words, 4...4, "proc name args body")
            var parameters: [(name: String, fallback: TclValue?)] = []
            for parameter in try tcl.list(words[2]) {
                let parts = try tcl.list(parameter)
                guard let name = parts.first else { throw .failure("argument with no name") }
                parameters.append((name.string, parts.count > 1 ? parts[1] : nil))
            }
            tcl.define(words[1].string, parameters: parameters, body: words[3])
            return .empty
        }
        register("namespace") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("namespace subcommand ?arg ...?") }
            switch words[1].string {
            case "eval":
                guard words.count > 3 else { throw .usage("namespace eval name arg ?arg...?") }
                return try tcl.evaluate(Self.concatenated(words[3...]), inNamespace: words[2].string)
            case "current": return .string("::" + tcl.frames[tcl.frames.count - 1].namespace)
            case "export", "ensemble", "import": return .empty
            case let name: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
            }
        }
        register("package") { _, words throws(Interruption) in
            // Everything there is, is built in; a script that asks for more should hear so.
            guard words.count > 2, words[1].string == "require" else { return .empty }
            let name = words[words[2].string == "-exact" && words.count > 3 ? 3 : 2].string
            guard name == "Tcl" else { throw .failure("can't find package \(name)") }
            return .string("8.6")
        }
        register("info") { tcl, words throws(Interruption) in try tcl.runInfo(words) }
    }

    // MARK: Helpers

    static func require(_ words: [TclValue], _ range: some RangeExpression<Int>, _ usage: String) throws(Interruption) {
        guard range.contains(words.count) else { throw .usage(usage) }
    }

    /// Joins words the way `concat` does. A single word stays as it is.
    static func concatenated(_ words: ArraySlice<TclValue>) -> TclValue {
        if words.count == 1, let only = words.first { return only }
        return .string(
            words.map { String(Substring($0.string[...].utf8.trimmingSpace())) }.filter { !$0.isEmpty }
                .joined(separator: " "))
    }

    /// Runs the body of a loop. Returns `false` if it broke out.
    private func runBody(_ body: TclValue) throws(Interruption) -> Bool {
        try Self.untilBreak { () throws(Interruption) in try evaluate(body) }
    }

    private static func untilBreak(_ body: () throws(Interruption) -> Void) throws(Interruption) -> Bool {
        do throws(Interruption) {
            try body()
        } catch .brokeOff {
            return false
        } catch .continued {
        }
        return true
    }

    /// Goes through one or more lists, several items at a time if there are several variables.
    private func forEach(
        _ words: [TclValue], _ body: (TclValue) throws(Interruption) -> Bool
    ) throws(Interruption) {
        guard words.count >= 4, words.count.isMultiple(of: 2) else {
            throw .usage("\(words[0].string) varList list ?varList list ...? command")
        }
        var loops: [(names: [TclValue], items: [TclValue])] = []
        for index in stride(from: 1, to: words.count - 1, by: 2) {
            let names = try list(words[index])
            guard !names.isEmpty else { throw .failure("\(words[0].string) varlist is empty") }
            loops.append((names, try list(words[index + 1])))
        }
        let rounds = loops.map { ($0.items.count + $0.names.count - 1) / $0.names.count }.max() ?? 0
        for round in 0..<rounds {
            for (names, items) in loops {
                for (offset, name) in names.enumerated() {
                    let index = round * names.count + offset
                    try set(name.string, to: index < items.count ? items[index] : .empty)
                }
            }
            guard try body(words[words.count - 1]) else { return }
        }
    }

    private func runIf(_ words: [TclValue]) throws(Interruption) -> TclValue {
        var index = 1
        while index < words.count {
            guard index + 1 < words.count else {
                throw .failure("wrong # args: no script following \"\(words[index].string)\" argument")
            }
            let isTrue = try expression(words[index].string).isTrue(in: self)
            index += words[index + 1].string == "then" ? 2 : 1
            guard index < words.count else { throw .failure("wrong # args: no script following \"then\" argument") }
            if isTrue { return try evaluate(words[index]) }
            index += 1
            guard index < words.count else { return .empty }
            if words[index].string == "elseif" {
                index += 1
                continue
            }
            if words[index].string == "else" { index += 1 }
            guard index == words.count - 1 else {
                throw .failure("wrong # args: extra words after \"else\" clause in \"if\" command")
            }
            return try evaluate(words[index])
        }
        throw .failure("wrong # args: no expression after \"\(words[words.count - 1].string)\" argument")
    }

    private func runSwitch(_ words: [TclValue]) throws(Interruption) -> TclValue {
        var (index, style, ignoresCase) = (1, "-exact", false)
        // With two arguments the first is always the string: it may be a negative number.
        options: while index < words.count - 2 {
            let option = words[index].string
            guard option.hasPrefix("-") else { break }
            index += 1
            switch option {
            case "--": break options
            case "-nocase": ignoresCase = true
            case "-exact", "-glob", "-regexp": style = option
            default: throw .failure("bad option \"\(option)\": must be -exact, -glob, -nocase, -regexp, or --")
            }
        }
        guard index + 1 < words.count else {
            throw .usage("switch ?-option ...? string ?pattern body ...? ?default body?")
        }
        let subject = words[index].string
        let cases = index + 2 == words.count ? try list(words[index + 1]) : Array(words[(index + 1)...])
        guard cases.count.isMultiple(of: 2) else { throw .failure("extra switch pattern with no body") }
        for position in stride(from: 0, to: cases.count, by: 2) {
            let pattern = cases[position].string
            let isDefault = pattern == "default" && position == cases.count - 2
            let isMatch = try matches(subject, pattern, style: style, ignoresCase: ignoresCase)
            guard isDefault || isMatch else { continue }
            // A body of “-” means “the same as the next one”.
            for body in stride(from: position + 1, to: cases.count, by: 2) where cases[body].string != "-" {
                return try evaluate(cases[body])
            }
            throw .failure("no body specified for pattern \"\(pattern)\"")
        }
        return .empty
    }

    func matches(
        _ text: String, _ pattern: String, style: String, ignoresCase: Bool
    ) throws(Interruption) -> Bool {
        switch style {
        case "-glob": return Self.glob(pattern, matches: text, ignoringCase: ignoresCase)
        case "-regexp": return try Self.contains(text, pattern, ignoringCase: ignoresCase)
        default: return ignoresCase ? text.lowercased() == pattern.lowercased() : text == pattern
        }
    }

    // MARK: Leaving and catching

    private static let codes: [String: Interruption.Code] = [
        "ok": .ok, "error": .error, "return": .return, "break": .break, "continue": .continue,
    ]

    private func runReturn(_ words: [TclValue]) throws(Interruption) -> TclValue {
        var (index, code, level) = (1, Interruption.Code.ok, 1)
        while index + 1 < words.count, words[index].string.hasPrefix("-") {
            let value = words[index + 1]
            switch words[index].string {
            case "-code":
                guard
                    let known = Self.codes[value.string]
                        ?? value.integer.flatMap({ Int(exactly: $0) }).flatMap(Interruption.Code.init)
                else { throw .failure("bad completion code \"\(value.string)\"") }
                code = known
            case "-level": level = try integer(value)
            default: break  // `-errorcode` and the like: nothing here ever looks at them
            }
            index += 2
        }
        let result = index < words.count ? words[index] : .empty
        if level == 0 { return try complete(result, code) }
        throw .returned(result, level: level, code: code)
    }

    /// How a script ended: the number `catch` reports, the result, and the options.
    private func outcome(of script: TclValue) throws(Interruption) -> (Int, TclValue, TclDictionary, Interruption?) {
        var options = TclDictionary()
        var (code, result, interruption) = (0, TclValue.empty, Interruption?.none)
        do throws(Interruption) {
            result = try evaluate(script)
        } catch {
            interruption = error
            switch error {
            case .stopped: throw error
            case .failed(let failure):
                (code, result) = (1, .string(failure.message))
                options["-errorinfo"] = .string(failure.trace)
                try set("::errorInfo", to: .string(failure.trace))
            case .returned(let value, _, _): (code, result) = (2, value)
            case .brokeOff: code = 3
            case .continued: code = 4
            }
        }
        options["-code"] = TclValue(code)
        options["-level"] = TclValue(0)
        return (code, result, options, interruption)
    }

    private func runCatch(_ words: [TclValue]) throws(Interruption) -> TclValue {
        try Self.require(words, 2...4, "catch script ?resultVarName? ?optionVarName?")
        let (code, result, options, _) = try outcome(of: words[1])
        if words.count > 2 { try set(words[2].string, to: result) }
        if words.count > 3 { try set(words[3].string, to: .dictionary(options)) }
        return TclValue(code)
    }

    private func runTry(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count >= 2 else { throw .usage("try body ?handler ...? ?finally script?") }
        var (code, result, options, interruption) = try outcome(of: words[1])
        var (index, isHandled, cleanup) = (2, false, TclValue?.none)
        while index < words.count {
            let kind = words[index].string
            guard index + (kind == "finally" ? 1 : 3) < words.count else {
                throw .failure("wrong # args to \(kind) clause")
            }
            if kind == "finally" {
                cleanup = words[index + 1]
                break
            }
            // `trap` selects by error code, which nothing here sets; it catches every error.
            let wanted = kind == "trap" ? 1 : Self.codes[words[index + 1].string]?.rawValue
            if !isHandled, wanted == code {
                isHandled = true
                let names = try list(words[index + 2])
                if let name = names.first { try set(name.string, to: result) }
                if names.count > 1 { try set(names[1].string, to: .dictionary(options)) }
                (code, result, options, interruption) = try outcome(of: words[index + 3])
            }
            index += 4
        }
        if let cleanup { try evaluate(cleanup) }
        if let interruption { throw interruption }
        return result
    }

    // MARK: Looking at the interpreter

    enum Level {
        case above(Int)
        case absolute(Int)
    }

    /// Reads a level such as `1` or `#0`, or returns `nil` if this is not one.
    func level(_ value: TclValue) -> Level? {
        let text = value.string
        if text.hasPrefix("#") { return Int(text.dropFirst()).map(Level.absolute) }
        return Int(text).map(Level.above)
    }

    func frameIndex(_ level: Level, _ word: TclValue) throws(Interruption) -> Int {
        let index =
            switch level {
            case .above(let count): count < 0 ? -1 : frames.count - 1 - count
            case .absolute(let index): index
            }
        guard frames.indices.contains(index) else { throw .failure("bad level \"\(word.string)\"") }
        return index
    }

    private func runInfo(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count > 1 else { throw .usage("info subcommand ?arg ...?") }
        let pattern = words.count > 2 ? words[2].string : "*"
        func matching(_ names: some Sequence<String>) -> TclValue {
            .list(names.filter { Self.glob(pattern, matches: $0) }.sorted().map(TclValue.string))
        }
        switch words[1].string {
        case "exists": return TclValue(exists(pattern))
        case "level":
            guard words.count > 2 else { return TclValue(frames.count - 1) }
            // `info level 0` is the call being made, and negative numbers are the callers.
            let level = try integer(words[2])
            let index = level > 0 ? level : frames.count - 1 + level
            guard frames.indices.contains(index) else { throw .failure("bad level \"\(words[2].string)\"") }
            return .list(frames[index].call)
        case "procs": return matching(procedures.keys)
        case "commands": return matching(Array(procedures.keys) + Array(commands.keys))
        case "vars", "locals": return matching(frames[frames.count - 1].variables.keys)
        case "globals": return matching(frames[0].variables.keys)
        case "args":
            guard let procedure = procedures[pattern] else { throw .failure("\"\(pattern)\" isn't a procedure") }
            return .list(procedure.parameters.map { .string($0.name) })
        case "body":
            guard let procedure = procedures[pattern] else { throw .failure("\"\(pattern)\" isn't a procedure") }
            return procedure.body
        case "tclversion": return .string("8.6")
        case "patchlevel": return .string("8.6.0")
        case let name: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
        }
    }
}
