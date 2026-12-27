/// Runs scripts in a subset of Tcl 8.6.
///
/// It has the language and the commands that work on values, and nothing that reaches outside: no files, no processes,
/// no network. A template from the internet can therefore show you nonsense, but it cannot do harm.
/// docs/decisions/0005-templates.md explains why this exists; the files in `Commands` hold the commands.
///
/// A script is untrusted. It must not be able to crash the process, which is why everything it can nest has a limit
/// (``depthLimit``, `TclExpression.depthLimit`, `TclParser.depthLimit`, `TclValue.depthLimit`), and why arithmetic on its
/// numbers reports overflow instead of trapping. It may run forever, but not past the next ``checkCancellation()``.
///
/// Not thread-safe, and in need of a large stack: `Template` gives each run an interpreter and a thread of its own.
package final class TclInterpreter {
    typealias Command = (TclInterpreter, [TclValue]) throws(Interruption) -> TclValue

    /// The local variables of one procedure call or namespace.
    final class Frame {
        var variables: [String: Variable] = [:]
        /// The namespace that names are looked up in; empty for the global one.
        let namespace: String
        /// The words of the call, for `info level`.
        let call: [TclValue]

        init(namespace: String, call: [TclValue] = []) {
            self.namespace = namespace
            self.call = call
        }
    }

    /// A variable. A class, because `upvar` and `global` make two names for the same one.
    final class Variable {
        enum Storage {
            case unset
            case scalar(TclValue)
            case array([String: TclValue])
        }

        var storage = Storage.unset
    }

    struct Procedure {
        let name: String
        let parameters: [(name: String, fallback: TclValue?)]
        let body: TclValue
        let namespace: String
    }

    /// What the script printed with `puts`.
    private(set) var output: [String] = []
    private(set) var commands: [String: Command] = [:]
    private(set) var procedures: [String: Procedure] = [:]
    /// The call stack: the global variables first, the current procedure last.
    var frames = [Frame(namespace: "")]
    private var namespaces: [String: Frame] = [:]
    private let isCancelled: () -> Bool

    private var scripts: [String: TclScript] = [:]
    private var expressions: [String: TclExpression] = [:]
    private var lists: [String: [TclValue]] = [:]
    private var dictionaries: [String: TclDictionary] = [:]
    private var steps = 0
    private var depth = 0
    /// How many expressions are inside one another right now, over all the scripts on the stack.
    var expressionDepth = 0

    // TODO: When a Swift release that we require has guaranteed tail calls, see whether the script's nesting can leave the
    // stack, and this limit and the large thread with it. `become` was pitched in December 2026:
    // https://forums.swift.org/t/pitch-guaranteed-tail-calls-with-become/91738
    // It takes more than a new keyword here; docs/decisions/0005-templates.md explains why ("Tail calls").

    /// Deep enough for real recursion, and shallow enough for the stack that `Template` gives us.
    private static let depthLimit = 500
    /// The most text that one variable can hold, in bytes. A loop that goes on adding should end with a message before the
    /// computer runs out of memory.
    private static let textLimit = 64 << 20
    /// The most items that a list in a variable can hold. Twice the number of entries that a template can make.
    private static let listLimit = 1 << 22

    /// Commands that only decide what runs next. They do not appear in error traces, because the reference
    /// implementation compiles them away.
    private static let controlFlow: Set<String> = ["if", "while", "for", "foreach", "switch", "catch", "try", "expr"]

    /// - Parameter isCancelled: Asked every now and then whether to give up.
    init(isCancelled: @escaping () -> Bool = { false }) {
        self.isCancelled = isCancelled
        registerStandardCommands()
    }

    /// Runs a script in a new interpreter and returns its completion code and result, as the `catch` command would.
    package static func outcome(of script: String) -> (code: Int, result: String) {
        let interpreter = TclInterpreter()
        do throws(Interruption) {
            do throws(Interruption) {
                return (0, try interpreter.evaluate(.string(script)).string)
            } catch .returned(let value, _, let code) {
                return (0, try interpreter.complete(value, code).string)
            }
        } catch {
            return switch error {
            case .failed(let failure): (1, failure.message)
            case .returned(let value, _, _): (2, value.string)
            case .brokeOff: (3, "")
            case .continued: (4, "")
            case .stopped(let reason): (-1, reason)
            }
        }
    }

    func register(_ name: String, _ command: @escaping Command) {
        commands[name] = command
    }

    func log(_ text: String) {
        // Someone will print in a loop; the end of that is less interesting than the start.
        if output.count < 10_000 { output.append(text) }
    }

    // MARK: Running

    /// Runs a script and returns the result of its last command.
    @discardableResult
    func evaluate(_ value: TclValue) throws(Interruption) -> TclValue {
        try run(script(for: value.string))
    }

    /// Parses a script, or returns it from the cache.
    private func script(for text: String) throws(Interruption) -> TclScript {
        if let known = scripts[text] { return known }
        let script = try TclParser.parse(text)
        // A script that builds scripts could fill the cache with things that never run again.
        if scripts.count > 5000 { scripts.removeAll() }
        scripts[text] = script
        return script
    }

    /// Stops the script if the user has asked for it. Anything that takes long without running a script calls this.
    func checkCancellation() throws(Interruption) {
        if isCancelled() { throw .stopped("The template was stopped.") }
    }

    private func run(_ script: TclScript) throws(Interruption) -> TclValue {
        guard depth < Self.depthLimit else {
            throw .failure("too many nested evaluations (infinite loop?)")
        }
        depth += 1
        defer { depth -= 1 }
        // Every loop and every call passes through here.
        steps += 1
        if steps & 0x3FF == 0 { try checkCancellation() }
        var result = TclValue.empty
        for command in script.commands {
            // Let go of the last result: `lappend` returned the very list that the next one wants to grow.
            result = .empty
            result = try run(command)
        }
        return result
    }

    private func run(_ command: TclScript.Command) throws(Interruption) -> TclValue {
        var words: [TclValue] = []
        do throws(Interruption) {
            words.reserveCapacity(command.words.count)
            for word in command.words {
                let value = try substitute(word.parts)
                guard word.isExpanded else {
                    words.append(value)
                    continue
                }
                words += try list(value)
            }
            guard !words.isEmpty else { return .empty }
            return try call(words)
        } catch .failed(var failure) {
            if !Self.controlFlow.contains(words.first?.string ?? "") { failure.add(command: command.source) }
            failingLine = command.line
            throw .failed(failure)
        }
    }

    /// The line, within its script, of the command that failed last; for “(procedure "x" line 3)”.
    private(set) var failingLine = 0

    /// Calls a command or procedure with its words already substituted.
    func call(_ words: [TclValue]) throws(Interruption) -> TclValue {
        let name = words[0].string
        for candidate in candidates(for: name) {
            if let procedure = procedures[candidate] { return try call(procedure, words) }
            if let command = commands[candidate] { return try command(self, words) }
        }
        throw .failure("invalid command name \"\(name)\"")
    }

    /// The full names a short one could stand for: first in the current namespace, then in the global one.
    private func candidates(for name: String) -> [String] {
        if name.hasPrefix("::") { return [String(name.dropFirst(2))] }
        let namespace = frames[frames.count - 1].namespace
        return namespace.isEmpty ? [name] : ["\(namespace)::\(name)", name]
    }

    private func call(_ procedure: Procedure, _ words: [TclValue]) throws(Interruption) -> TclValue {
        let frame = Frame(namespace: procedure.namespace, call: words)
        var arguments = words.dropFirst()
        for (index, parameter) in procedure.parameters.enumerated() {
            let value: TclValue
            if parameter.name == "args", index == procedure.parameters.count - 1 {
                value = .list(Array(arguments))
                arguments = []
            } else if let next = arguments.popFirst() {
                value = next
            } else if let fallback = parameter.fallback {
                value = fallback
            } else {
                throw usage(of: procedure, calledAs: words[0].string)
            }
            let variable = Variable()
            variable.storage = .scalar(value)
            frame.variables[parameter.name] = variable
        }
        guard arguments.isEmpty else { throw usage(of: procedure, calledAs: words[0].string) }

        frames.append(frame)
        defer { frames.removeLast() }
        do throws(Interruption) {
            return try evaluate(procedure.body)
        } catch {
            switch error {
            case .returned(let value, let level, let code):
                if level > 1 { throw .returned(value, level: level - 1, code: code) }
                return try complete(value, code)
            case .brokeOff: throw .failure("invoked \"break\" outside of a loop")
            case .continued: throw .failure("invoked \"continue\" outside of a loop")
            case .stopped: throw error
            case .failed(var failure):
                failure.add(place: "procedure \"\(words[0].string)\" line \(failingLine)")
                throw .failed(failure)
            }
        }
    }

    /// Carries out what `return -code` asked for, in the caller.
    func complete(_ value: TclValue, _ code: Interruption.Code) throws(Interruption) -> TclValue {
        switch code {
        case .ok: return value
        case .error: throw .failure(value.string)
        case .return: throw .returned(value)
        case .break: throw .brokeOff
        case .continue: throw .continued
        }
    }

    private func usage(of procedure: Procedure, calledAs name: String) -> Interruption {
        let parameters = procedure.parameters.enumerated().map { index, parameter in
            if parameter.name == "args", index == procedure.parameters.count - 1 { return "?arg ...?" }
            return parameter.fallback == nil ? parameter.name : "?\(parameter.name)?"
        }
        return .usage(([name] + parameters).joined(separator: " "))
    }

    func define(_ name: String, parameters: [(name: String, fallback: TclValue?)], body: TclValue) {
        let full = qualified(name)
        let namespace = full.range(ofLast: "::").map { String(full[..<$0.lowerBound]) } ?? ""
        procedures[full] = Procedure(name: full, parameters: parameters, body: body, namespace: namespace)
    }

    /// The full name of something defined here, without the leading `::`.
    private func qualified(_ name: String) -> String {
        if name.hasPrefix("::") { return String(name.dropFirst(2)) }
        let namespace = frames[frames.count - 1].namespace
        return namespace.isEmpty ? name : "\(namespace)::\(name)"
    }

    /// Runs a script with the variables and commands of a namespace.
    func evaluate(_ script: TclValue, inNamespace name: String) throws(Interruption) -> TclValue {
        frames.append(namespace(qualified(name)))
        defer { frames.removeLast() }
        return try evaluate(script)
    }

    private func namespace(_ name: String) -> Frame {
        if name.isEmpty { return frames[0] }
        if let known = namespaces[name] { return known }
        let frame = Frame(namespace: name)
        namespaces[name] = frame
        return frame
    }

    /// Runs something in the variables of a caller, as `uplevel` does.
    ///
    /// - Precondition: `index` is a valid index of ``frames``, such as `frameIndex` returns.
    func evaluate(_ script: TclValue, atLevel index: Int) throws(Interruption) -> TclValue {
        let saved = frames
        frames = Array(frames[...index])
        defer { frames = saved }
        return try evaluate(script)
    }

    // MARK: Substitution

    func substitute(_ parts: [TclScript.Part]) throws(Interruption) -> TclValue {
        // A word that is one thing keeps that thing's own form, so numbers stay numbers and lists stay lists.
        if parts.count == 1 { return try value(of: parts[0]) }
        var text = ""
        for part in parts { text += try value(of: part).string }
        return .string(text)
    }

    private func value(of part: TclScript.Part) throws(Interruption) -> TclValue {
        switch part {
        case .text(let value): return value
        case .command(let script): return try run(script)
        case .variable(let name, let index):
            guard let index else { return try get(name, nil) }
            return try get(name, substitute(index).string)
        }
    }

    /// Works out an expression, parsing it if it is new.
    func expression(_ text: String) throws(Interruption) -> TclExpression {
        if let known = expressions[text] { return known }
        let expression = try TclExpression.parse(text)
        if expressions.count > 5000 { expressions.removeAll() }
        expressions[text] = expression
        return expression
    }

    // MARK: Variables

    /// Finds a variable by name, making an unset one if asked to.
    func variable(_ name: String, creating: Bool) -> Variable? {
        var frame = frames[frames.count - 1]
        var local = name
        if let separator = name.range(ofLast: "::") {
            var path = String(name[..<separator.lowerBound])
            if path.hasPrefix("::") { path.removeFirst(2) } else if !name.hasPrefix("::") { path = qualified(path) }
            frame = namespace(path)
            local = String(name[separator.upperBound...])
        }
        if let known = frame.variables[local] { return known }
        guard creating else { return nil }
        let variable = Variable()
        frame.variables[local] = variable
        return variable
    }

    /// Makes a local name stand for a variable elsewhere on the stack.
    func link(_ local: String, to name: String, in frame: Int) throws(Interruption) {
        guard TclVariableName.split(name).element == nil else {
            throw .failure("can't link to \"\(name)\": linking to one element of an array is not supported")
        }
        let saved = frames
        frames = Array(frames[...frame])
        let target = variable(name, creating: true)
        frames = saved
        let last = local.range(ofLast: "::").map { String(local[$0.upperBound...]) } ?? local
        frames[frames.count - 1].variables[last] = target
    }

    func get(_ name: String) throws(Interruption) -> TclValue {
        let (base, element) = TclVariableName.split(name)
        return try get(base, element)
    }

    private func get(_ name: String, _ element: String?) throws(Interruption) -> TclValue {
        let full = element.map { "\(name)(\($0))" } ?? name
        switch (variable(name, creating: false)?.storage ?? .unset, element) {
        case (.scalar(let value), nil): return value
        case (.array(let values), let element?):
            guard let value = values[element] else {
                throw .failure("can't read \"\(full)\": no such element in array")
            }
            return value
        case (.array, nil): throw .failure("can't read \"\(full)\": variable is array")
        case (.scalar, _?): throw .failure("can't read \"\(full)\": variable isn't array")
        case (.unset, _): throw .failure("can't read \"\(full)\": no such variable")
        }
    }

    @discardableResult
    func set(_ name: String, to value: TclValue) throws(Interruption) -> TclValue {
        switch value {
        case .string(let text) where text.utf8.count > Self.textLimit:
            throw .failure("the text for \"\(name)\" is too long")
        case .nested(let items, _) where items.count > Self.listLimit:
            throw .failure("the list for \"\(name)\" is too long")
        default: break
        }
        let (base, element) = TclVariableName.split(name)
        guard let variable = variable(base, creating: true) else { return value }
        switch (variable.storage, element) {
        case (.unset, nil), (.scalar, nil): variable.storage = .scalar(value)
        case (.unset, let element?): variable.storage = .array([element: value])
        case (.array(var values), let element?):
            variable.storage = .unset  // so that the dictionary is unique and can be changed in place
            values[element] = value
            variable.storage = .array(values)
        case (.array, nil): throw .failure("can't set \"\(name)\": variable is array")
        case (.scalar, _?): throw .failure("can't set \"\(name)\": variable isn't array")
        }
        return value
    }

    /// Changes a variable in place. The value is taken out while `body` runs, so that growing a list does not copy it; for
    /// the same reason nothing else may hold on to it. A `body` that throws must leave the value as it was.
    func update(
        _ name: String, orCreate initial: TclValue?, _ body: (inout TclValue) throws(Interruption) -> Void
    ) throws(Interruption) -> TclValue {
        var value: TclValue
        if let initial, !exists(name) { value = initial } else { value = try get(name) }
        if TclVariableName.split(name).element == nil {
            variable(name, creating: false)?.storage = .unset
        }
        do throws(Interruption) {
            try body(&value)
        } catch {
            try set(name, to: value)
            throw error
        }
        return try set(name, to: value)
    }

    func exists(_ name: String) -> Bool {
        let (base, element) = TclVariableName.split(name)
        return switch (variable(base, creating: false)?.storage ?? .unset, element) {
        case (.unset, _), (.scalar, _?): false
        case (.array(let values), let element?): values[element] != nil
        default: true
        }
    }

    func unset(_ name: String) -> Bool {
        guard exists(name) else { return false }
        let (base, element) = TclVariableName.split(name)
        guard let variable = variable(base, creating: false) else { return false }
        if let element, case .array(var values) = variable.storage {
            values[element] = nil
            variable.storage = .array(values)
        } else {
            variable.storage = .unset
        }
        return true
    }

    // MARK: Conversions that fail the Tcl way

    func list(_ value: TclValue) throws(Interruption) -> [TclValue] {
        try remembering(value, in: \.lists) { $0.list }.orThrow("unmatched open brace in list")
    }

    func dictionary(_ value: TclValue) throws(Interruption) -> TclDictionary {
        try remembering(value, in: \.dictionaries) { $0.dictionary }.orThrow("missing value to go with key")
    }

    /// Converts a value, or returns what came of it the last time if it is a long text.
    ///
    /// A script's tables are texts, and it looks things up in them again and again. The reference implementation keeps
    /// the converted form in the value itself; values here are plain values, so it is kept beside them.
    private func remembering<Result>(
        _ value: TclValue, in cache: ReferenceWritableKeyPath<TclInterpreter, [String: Result]>,
        _ convert: (TclValue) -> Result?
    ) -> Result? {
        guard case .string(let text) = value, text.utf8.count > 40 else { return convert(value) }
        if let known = self[keyPath: cache][text] { return known }
        guard let result = convert(value) else { return nil }
        if self[keyPath: cache].count > 500 { self[keyPath: cache].removeAll() }
        self[keyPath: cache][text] = result
        return result
    }

    /// The bytes of a value. Unlike `TclValue.bytes` this fails if there are none to be had, rather than letting a command
    /// go on with nothing and call it a success.
    func bytes(_ value: TclValue) throws(Interruption) -> [UInt8] {
        try value.bytes.orThrow("the bytes cannot be read, or there are too many")
    }

    func integer(_ value: TclValue) throws(Interruption) -> Int {
        guard let number = value.integer else { throw .failure("expected integer but got \"\(value.string)\"") }
        guard let result = Int(exactly: number) else { throw .failure("integer value too large to represent") }
        return result
    }
}

extension String {
    /// The last place `separator` occurs. Here because the standard library only finds the first.
    func range(ofLast separator: String) -> Range<Index>? {
        var result: Range<Index>?
        var start = startIndex
        while let found = self[start...].firstRange(of: separator) {
            result = found
            start = found.upperBound
        }
        return result
    }
}

extension Optional {
    fileprivate func orThrow(_ message: String) throws(Interruption) -> Wrapped {
        guard let self else { throw .failure(message) }
        return self
    }
}
