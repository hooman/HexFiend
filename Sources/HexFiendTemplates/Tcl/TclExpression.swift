internal import HexFiendCore

#if canImport(Darwin)
    internal import Darwin
#else
    internal import Glibc
#endif

/// The language inside `expr` and the conditions of `if`, `while` and `for`.
///
/// Parsed once into a tree. Unlike the rest of Tcl it has numbers, operators and precedence, much like C: see `expr(n)`.
indirect enum TclExpression {
    case value(TclValue)
    /// A variable, a command, or a quoted string with either inside.
    case substitution([TclScript.Part])
    case unary(Character, TclExpression)
    case binary(Operator, TclExpression, TclExpression)
    case condition(TclExpression, TclExpression, TclExpression)
    case call(String, [TclExpression])

    enum Operator: String {
        case power = "**"
        case multiply = "*"
        case divide = "/"
        case remainder = "%"
        case add = "+"
        case subtract = "-"
        case shiftLeft = "<<"
        case shiftRight = ">>"
        case lessOrEqual = "<="
        case greaterOrEqual = ">="
        case less = "<"
        case greater = ">"
        case equal = "=="
        case unequal = "!="
        case sameText = "eq"
        case differentText = "ne"
        case isIn = "in"
        case isNotIn = "ni"
        case bitAnd = "&"
        case bitXor = "^"
        case bitOr = "|"
        case and = "&&"
        case or = "||"

        var precedence: Int {
            switch self {
            case .power: 12
            case .multiply, .divide, .remainder: 11
            case .add, .subtract: 10
            case .shiftLeft, .shiftRight: 9
            case .less, .greater, .lessOrEqual, .greaterOrEqual: 8
            case .equal, .unequal: 7
            case .sameText, .differentText: 6
            case .isIn, .isNotIn: 5
            case .bitAnd: 4
            case .bitXor: 3
            case .bitOr: 2
            case .and: 1
            case .or: 0
            }
        }
    }
}

// MARK: - Parsing

extension TclExpression {
    /// The most operators in one expression. A row of them, `1+1+1+…`, makes a tree as deep as it is long.
    private static let operatorLimit = 5000

    static func parse(_ text: String) throws(Interruption) -> TclExpression {
        var parser = Parser(text: Array(text.utf8), original: text)
        let result = try parser.ternary()
        guard parser.isAtEnd else { throw parser.syntaxError() }
        return result
    }

    /// Precedence climbing: read an operand, then take operators as long as they bind at least as tightly as asked.
    private struct Parser {
        let text: [UInt8]
        let original: String
        var index = 0
        var depth = 0
        var operatorCount = 0

        var isAtEnd: Bool {
            mutating get {
                skipSpace()
                return index == text.count
            }
        }

        func syntaxError() -> Interruption {
            .failure("syntax error in expression \"\(original)\"")
        }

        mutating func ternary() throws(Interruption) -> TclExpression {
            // Every nested level of anything passes through here; stop long before the stack does.
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { throw .failure("expression is nested too deeply") }
            let condition = try binary(atLeast: 0)
            guard take("?") else { return condition }
            let first = try ternary()
            guard take(":") else { throw syntaxError() }
            return .condition(condition, first, try ternary())
        }

        mutating func binary(atLeast precedence: Int) throws(Interruption) -> TclExpression {
            var left = try unary()
            while let (`operator`, length) = peekOperator(), `operator`.precedence >= precedence {
                index += length
                operatorCount += 1
                guard operatorCount <= TclExpression.operatorLimit else { throw .failure("expression is too long") }
                // `**` groups to the right: 2**3**2 is 2**9.
                let right = try binary(atLeast: `operator`.precedence + (`operator` == .power ? 0 : 1))
                left = .binary(`operator`, left, right)
            }
            return left
        }

        private mutating func peekOperator() -> (TclExpression.Operator, Int)? {
            skipSpace()
            for length in [2, 1] where index + length <= text.count {
                let symbol = String(decoding: text[index..<index + length], as: UTF8.self)
                guard let found = TclExpression.Operator(rawValue: symbol) else { continue }
                // `eq`, `ne`, `in` and `ni` are words, so they must not run on.
                let isWord = TclParser.isNameByte(text[index])
                if isWord, index + length < text.count, TclParser.isNameByte(text[index + length]) { continue }
                return (found, length)
            }
            return nil
        }

        mutating func unary() throws(Interruption) -> TclExpression {
            skipSpace()
            guard index < text.count else {
                throw .failure("missing operand at _@_\nin expression \"\(original)_@_\"")
            }
            guard "-+!~".utf8.contains(text[index]) else { return try operand() }
            let symbol = Character(Unicode.Scalar(text[index]))
            index += 1
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { throw .failure("expression is nested too deeply") }
            return .unary(symbol, try unary())
        }

        mutating func operand() throws(Interruption) -> TclExpression {
            switch text[index] {
            case UInt8(ascii: "("):
                index += 1
                let inner = try ternary()
                guard take(")") else { throw syntaxError() }
                return inner
            case UInt8(ascii: "{"):
                guard let end = TclParser.endOfBraces(text, from: index) else { throw .failure("missing close-brace") }
                defer { index = end }
                return .value(.string(String(decoding: text[index + 1..<end - 1], as: UTF8.self)))
            case UInt8(ascii: "\""):
                let start = index + 1
                index = start
                try skip(until: UInt8(ascii: "\""))
                defer { index += 1 }
                return .substitution(try TclParser.parts(Array(text[start..<index])))
            case UInt8(ascii: "$"), UInt8(ascii: "["):
                let start = index
                try skipSubstitution()
                return .substitution(try TclParser.parts(Array(text[start..<index])))
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."):
                return try number()
            default:
                return try word()
            }
        }

        private mutating func number() throws(Interruption) -> TclExpression {
            var end = index
            let isPrefixed =
                text[index] == UInt8(ascii: "0") && index + 1 < text.count
                && "xXbBoO".utf8.contains(text[index + 1])
            while end < text.count {
                let byte = text[end]
                let isExponentSign =
                    (byte == UInt8(ascii: "+") || byte == UInt8(ascii: "-")) && end > index && !isPrefixed
                    && text[end - 1] | 0x20 == UInt8(ascii: "e")
                guard TclParser.isNameByte(byte) || byte == UInt8(ascii: ".") || isExponentSign else { break }
                end += 1
            }
            let literal = String(decoding: text[index..<end], as: UTF8.self)
            guard let value = TclValue.number(literal) else { throw syntaxError() }
            index = end
            return .value(value)
        }

        private mutating func word() throws(Interruption) -> TclExpression {
            let start = index
            while index < text.count, TclParser.isNameByte(text[index]) || text[index] == UInt8(ascii: ":") {
                index += 1
            }
            let word = String(decoding: text[start..<index], as: UTF8.self)
            guard !word.isEmpty else { throw syntaxError() }
            guard take("(") else {
                guard TclValue.string(word).boolean != nil || TclValue.number(word) != nil else {
                    throw .failure("invalid bareword \"\(word)\"")
                }
                return .value(.string(word))
            }
            var arguments: [TclExpression] = []
            if !take(")") {
                repeat { arguments.append(try ternary()) } while take(",")
                guard take(")") else { throw syntaxError() }
            }
            return .call(word, arguments)
        }

        private mutating func skip(until end: UInt8) throws(Interruption) {
            while index < text.count, text[index] != end {
                switch text[index] {
                case UInt8(ascii: "["): try skipSubstitution()
                case UInt8(ascii: "\\"): index += 2
                default: index += 1
                }
            }
            guard index < text.count else { throw syntaxError() }
        }

        /// Moves past `$name`, `$name(…)`, `${…}` or `[…]`.
        private mutating func skipSubstitution() throws(Interruption) {
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { throw .failure("expression is nested too deeply") }
            if text[index] == UInt8(ascii: "[") {
                index += 1
                while index < text.count, text[index] != UInt8(ascii: "]") {
                    switch text[index] {
                    case UInt8(ascii: "["): try skipSubstitution()
                    case UInt8(ascii: "\\"): index += 2
                    case UInt8(ascii: "{"):
                        guard let end = TclParser.endOfBraces(text, from: index) else {
                            throw .failure("missing close-brace")
                        }
                        index = end
                    case UInt8(ascii: "\""):
                        index += 1
                        try skip(until: UInt8(ascii: "\""))
                        index += 1
                    default: index += 1
                    }
                }
                guard index < text.count else { throw .failure("missing close-bracket") }
                index += 1
                return
            }
            index += 1
            if index < text.count, text[index] == UInt8(ascii: "{") {
                try skip(until: UInt8(ascii: "}"))
                index += 1
                return
            }
            while index < text.count {
                if TclParser.isNameByte(text[index]) {
                    index += 1
                } else if text[index...].starts(with: "::".utf8) {
                    index += 2
                } else {
                    break
                }
            }
            if index < text.count, text[index] == UInt8(ascii: "(") {
                try skip(until: UInt8(ascii: ")"))
                index += 1
            }
        }

        private mutating func take(_ symbol: Unicode.Scalar) -> Bool {
            skipSpace()
            guard index < text.count, text[index] == UInt8(ascii: symbol) else { return false }
            index += 1
            return true
        }

        private mutating func skipSpace() {
            while index < text.count {
                let isContinuation =
                    text[index] == UInt8(ascii: "\\") && index + 1 < text.count && text[index + 1] == 0x0A
                guard text[index] == 0x20 || (0x09...0x0D).contains(text[index]) || isContinuation else { return }
                index += isContinuation ? 2 : 1
            }
        }
    }
}

// MARK: - Evaluating

extension TclExpression {
    /// How many levels of expressions can be evaluated inside one another, over all scripts on the stack. A script can nest
    /// 500 deep, with a long expression at each level; together those would not fit on any stack.
    private static let depthLimit = 20_000

    func evaluate(in interpreter: TclInterpreter) throws(Interruption) -> TclValue {
        guard interpreter.expressionDepth < Self.depthLimit else {
            throw .failure("too many nested evaluations (infinite loop?)")
        }
        interpreter.expressionDepth += 1
        defer { interpreter.expressionDepth -= 1 }
        switch self {
        case .value(let value):
            return value
        case .substitution(let parts):
            return try interpreter.substitute(parts)
        case .condition(let condition, let first, let second):
            return try (condition.isTrue(in: interpreter) ? first : second).evaluate(in: interpreter)
        case .unary(let symbol, let operand):
            return try Self.apply(symbol, to: operand.evaluate(in: interpreter))
        case .binary(.and, let left, let right):
            return TclValue(try left.isTrue(in: interpreter) ? right.isTrue(in: interpreter) : false)
        case .binary(.or, let left, let right):
            return TclValue(try left.isTrue(in: interpreter) ? true : right.isTrue(in: interpreter))
        case .binary(let `operator`, let left, let right):
            return try Self.apply(`operator`, left.evaluate(in: interpreter), right.evaluate(in: interpreter))
        case .call(let name, let arguments):
            var values: [TclValue] = []
            for argument in arguments { values.append(try argument.evaluate(in: interpreter)) }
            return try Self.call(name, values)
        }
    }

    func isTrue(in interpreter: TclInterpreter) throws(Interruption) -> Bool {
        let value = try evaluate(in: interpreter)
        guard let result = value.boolean else {
            throw .failure("expected boolean value but got \"\(value.string)\"")
        }
        return result
    }

    private static func apply(_ symbol: Character, to value: TclValue) throws(Interruption) -> TclValue {
        if symbol == "!", let truth = value.boolean { return TclValue(!truth) }
        switch (symbol, value.number) {
        case ("-", .integer(let value)?): return try integer(.subtract, 0, value)
        case ("-", .double(let value)?): return .double(-value)
        case ("+", let number?): return number
        case ("~", .integer(let value)?): return .integer(~value)
        default: throw unusable(value, symbol)
        }
    }

    private static func unusable(_ value: TclValue, _ symbol: some CustomStringConvertible) -> Interruption {
        let kind =
            switch value.number {
            case .double: "floating-point value"
            case nil where value.string.isEmpty: "empty string"
            default: "non-numeric string"
            }
        return .failure("can't use \(kind) as operand of \"\(symbol)\"")
    }

    private static func apply(
        _ operator: Operator, _ left: TclValue, _ right: TclValue
    ) throws(Interruption) -> TclValue {
        switch `operator` {
        case .sameText: return TclValue(left.string == right.string)
        case .differentText: return TclValue(left.string != right.string)
        case .isIn, .isNotIn:
            guard let items = right.list else { throw .failure("unmatched open brace in list") }
            let text = left.string
            return TclValue(items.contains { $0.string == text } == (`operator` == .isIn))
        case .equal, .unequal, .less, .greater, .lessOrEqual, .greaterOrEqual:
            return TclValue(compare(`operator`, left, right))
        default:
            break
        }
        guard let first = left.number else { throw unusable(left, `operator`.rawValue) }
        guard let second = right.number else { throw unusable(right, `operator`.rawValue) }
        if case .integer(let a) = first, case .integer(let b) = second { return try integer(`operator`, a, b) }
        let (a, b) = (first.doubleValue, second.doubleValue)
        switch `operator` {
        case .add: return .double(a + b)
        case .subtract: return .double(a - b)
        case .multiply: return .double(a * b)
        case .divide: return .double(a / b)
        case .power: return .double(pow(a, b))
        default:
            // Only the bitwise operators are left, and they want whole numbers.
            if case .double = first { throw unusable(left, `operator`.rawValue) }
            throw unusable(right, `operator`.rawValue)
        }
    }

    /// Compares as numbers if both sides are numbers, and as text otherwise.
    private static func compare(_ operator: Operator, _ left: TclValue, _ right: TclValue) -> Bool {
        func holds<Value: Comparable>(_ a: Value, _ b: Value) -> Bool {
            switch `operator` {
            case .equal: a == b
            case .unequal: a != b
            case .less: a < b
            case .greater: a > b
            case .lessOrEqual: a <= b
            default: a >= b
            }
        }
        return switch (left.number, right.number) {
        case (.integer(let a)?, .integer(let b)?): holds(a, b)
        case (let a?, let b?): holds(a.doubleValue, b.doubleValue)
        default: holds(left.string, right.string)
        }
    }

    /// Calculates with whole numbers. An overflow is an error: a wrong number would be believed.
    static func integer(_ operator: Operator, _ a: Int128, _ b: Int128) throws(Interruption) -> TclValue {
        let (value, overflow): (Int128, Bool)
        switch `operator` {
        case .add: (value, overflow) = a.addingReportingOverflow(b)
        case .subtract: (value, overflow) = a.subtractingReportingOverflow(b)
        case .multiply: (value, overflow) = a.multipliedReportingOverflow(by: b)
        case .divide, .remainder:
            guard b != 0 else { throw .failure("divide by zero") }
            guard a != .min || b != -1 else { throw .failure("integer value too large to represent") }
            // Tcl rounds toward minus infinity, so a remainder has the sign of the divisor.
            let (quotient, remainder) = a.quotientAndRemainder(dividingBy: b)
            let isAdjusted = remainder != 0 && (remainder < 0) != (b < 0)
            let isDivision = `operator` == .divide
            return .integer(isDivision ? quotient - (isAdjusted ? 1 : 0) : remainder + (isAdjusted ? b : 0))
        case .shiftLeft:
            guard b >= 0 else { throw .failure("negative shift argument") }
            let result = b < 127 ? a << b : 0
            (value, overflow) = (result, a != 0 && (b >= 127 || result >> b != a))
        case .shiftRight:
            guard b >= 0 else { throw .failure("negative shift argument") }
            (value, overflow) = (a >> min(b, 127), false)
        case .bitAnd: (value, overflow) = (a & b, false)
        case .bitOr: (value, overflow) = (a | b, false)
        case .bitXor: (value, overflow) = (a ^ b, false)
        case .power:
            guard b >= 0 else {
                guard a != 0 else { throw .failure("exponentiation of zero by negative power") }
                return .integer(a == 1 ? 1 : a == -1 ? (b.isMultiple(of: 2) ? 1 : -1) : 0)
            }
            var (result, didOverflow) = (Int128(1), false)
            // Anything but 0, 1 and -1 overflows within 127 steps, and those three do not depend on the rest.
            for _ in 0..<min(b, 128 + b % 2) where !didOverflow {
                (result, didOverflow) = result.multipliedReportingOverflow(by: a)
            }
            (value, overflow) = (result, didOverflow)
        default:
            throw .failure("unknown operator")
        }
        // The reference implementation has numbers of any size. 128 bits hold every product of two 64-bit fields.
        guard !overflow else { throw .failure("integer value too large to represent") }
        return .integer(value)
    }

    // MARK: Functions

    private static let doubleFunctions: [String: @Sendable (Double) -> Double] = [
        "acos": acos, "asin": asin, "atan": atan, "cos": cos, "cosh": cosh, "exp": exp, "floor": floor, "ceil": ceil,
        "log": log, "log10": log10, "sin": sin, "sinh": sinh, "sqrt": sqrt, "tan": tan, "tanh": tanh,
    ]

    static func call(_ name: String, _ arguments: [TclValue]) throws(Interruption) -> TclValue {
        var numbers: [TclValue] = []
        for argument in arguments {
            if name == "bool" { continue }
            guard let number = argument.number else {
                throw .failure("expected floating-point number but got \"\(argument.string)\"")
            }
            numbers.append(number)
        }
        func requireCount(_ range: ClosedRange<Int>) throws(Interruption) {
            guard !range.contains(arguments.count) else { return }
            let amount = arguments.count < range.lowerBound ? "not enough" : "too many"
            throw .failure("\(amount) arguments for math function \"\(name)\"")
        }
        if let function = doubleFunctions[name] {
            try requireCount(1...1)
            return .double(function(numbers[0].doubleValue))
        }
        switch name {
        case "bool":
            try requireCount(1...1)
            guard let truth = arguments[0].boolean else {
                throw .failure("expected boolean value but got \"\(arguments[0].string)\"")
            }
            return TclValue(truth)
        case "abs":
            try requireCount(1...1)
            if case .integer(let value) = numbers[0] {
                return value < 0 ? try integer(.subtract, 0, value) : numbers[0]
            }
            return .double(abs(numbers[0].doubleValue))
        case "double":
            try requireCount(1...1)
            return .double(numbers[0].doubleValue)
        case "int", "wide", "entier", "round":
            try requireCount(1...1)
            let whole: Int128
            switch numbers[0] {
            case .integer(let value): whole = value
            case let number:
                let value = number.doubleValue
                guard let exact = Int128(exactly: name == "round" ? value.rounded() : value.rounded(.towardZero)) else {
                    throw .failure("integer value too large to represent")
                }
                whole = exact
            }
            // `int` and `wide` keep the low 64 bits, by definition.
            return .integer(name == "int" || name == "wide" ? Int128(Int64(truncatingIfNeeded: whole)) : whole)
        case "min", "max":
            try requireCount(1...Int.max)
            return numbers.dropFirst().reduce(numbers[0]) {
                compare(name == "min" ? .less : .greater, $1, $0) ? $1 : $0
            }
        case "pow", "atan2", "fmod", "hypot":
            try requireCount(2...2)
            let (a, b) = (numbers[0].doubleValue, numbers[1].doubleValue)
            let result =
                switch name {
                case "pow": pow(a, b)
                case "atan2": atan2(a, b)
                case "fmod": fmod(a, b)
                default: hypot(a, b)
                }
            return .double(result)
        default:
            throw .failure("invalid command name \"tcl::mathfunc::\(name)\"")
        }
    }
}

extension TclValue {
    /// This number as floating point; 0 if it is not a number, which callers have already ruled out.
    var doubleValue: Double {
        switch self {
        case .integer(let value): Double(value)
        case .double(let value): value
        default: 0
        }
    }
}
