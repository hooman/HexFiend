import Foundation
import HexFiendTemplates
import Testing

/// Compares the interpreter with the reference implementation of Tcl, whose answers are recorded in a file.
@Suite struct ConformanceTests {
    struct Case: CustomTestStringConvertible {
        let script: String
        let expected: String
        var testDescription: String { script }
    }

    static let cases: [Case] = {
        let folder = Bundle.module.url(forResource: "Conformance", withExtension: nil)
        func lines(_ name: String) -> [Substring] {
            let text = folder.flatMap { try? String(contentsOf: $0.appending(path: name), encoding: .utf8) } ?? ""
            return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        }
        var scripts: [String] = []
        for line in lines("scripts.tcl") {
            if line.hasPrefix(" ") { scripts[scripts.count - 1] += "\n" + line } else { scripts.append(String(line)) }
        }
        let expected = lines("expected.txt")
        // Without the files there would be no cases, and a test without cases passes.
        precondition(!scripts.isEmpty && scripts.count == expected.count, "run record.tcl again")
        return zip(scripts, expected).map { Case(script: $0, expected: String($1)) }
    }()

    @Test(arguments: cases) func `does what the reference implementation does`(_ case: Case) {
        let (code, result) = TclInterpreter.outcome(of: `case`.script)
        let shown = result.replacing("\\", with: "\\\\").replacing("\n", with: "\\n")
        // Only the first line of an error: the rest is advice, which changes from version to version.
        func relevant(_ outcome: String) -> Substring {
            outcome.hasPrefix("1")
                ? outcome[..<(outcome.firstRange(of: "\\n")?.lowerBound ?? outcome.endIndex)] : outcome[...]
        }
        #expect(relevant("\(code) \(shown)") == relevant(`case`.expected))
    }
}
