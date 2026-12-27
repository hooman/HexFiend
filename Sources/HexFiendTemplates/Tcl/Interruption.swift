/// Anything that stops a command before its natural end: a failure, or a `return`, `break` or `continue` on its way to
/// whatever it applies to.
///
/// One error type for all of them, because Tcl treats them as one thing: `catch` sees each as a number.
enum Interruption: Error {
    case failed(Failure)
    /// `level` is how many procedures are still to be left; `code` is what the last one then reports.
    case returned(TclValue, level: Int = 1, code: Code = .ok)
    case brokeOff
    case continued
    /// The user, or a limit, stopped the script. Not something `catch` can catch.
    case stopped(String)

    enum Code: Int {
        case ok, error, `return`, `break`, `continue`
    }

    struct Failure {
        var message: String
        /// The message followed by where it happened, innermost first; the variable `errorInfo`.
        var trace: String
        /// Whether nothing has been added to `trace` yet.
        var isFresh = true

        init(_ message: String) {
            self.message = message
            trace = message
        }

        mutating func add(command: String) {
            // Long commands are cut off, as in the reference implementation.
            let text = command.count > 150 ? command.prefix(150) + "..." : command[...]
            trace += "\n    \(isFresh ? "while executing" : "invoked from within")\n\"\(text)\""
            isFresh = false
        }

        mutating func add(place: String) {
            trace += "\n    (\(place))"
            isFresh = false
        }
    }

    static func failure(_ message: String) -> Interruption { .failed(Failure(message)) }

    static func usage(_ text: String) -> Interruption {
        .failure("wrong # args: should be \"\(text)\"")
    }
}
