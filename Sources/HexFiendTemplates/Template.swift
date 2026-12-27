public import Foundation
public import HexFiendCore
private import Synchronization

/// A script that takes a file apart: it names the fields, shows their values and arranges them in a tree.
///
/// Templates are written in Tcl with additional commands; <doc:TemplateReference> lists them. Read one from a file or
/// a string and run it on some bytes:
///
/// ```swift
/// let template = Template(name: "Size", source: "uint32 Size")
/// let result = await template.run(on: [1, 0, 0, 0])
/// print(result.text)  // Size: 1
/// ```
///
/// A template cannot read other files, start programs or use the network, so it is safe to run one you do not know. The
/// worst it can do is waste time and memory until you cancel it.
public struct Template: Identifiable, Sendable {
    /// Identifies the template in its library: the path within the templates folder, such as `Images/PNG.tcl`.
    public let id: String
    /// The name to show, such as `PNG`.
    public let name: String
    /// The script.
    public let source: String
    /// The file it came from, if any.
    public let url: URL?
    /// What the comment at the top of the script says about it.
    public let metadata: Metadata
    /// The bytes that the script says it needs, from its `requires` commands.
    let requirements: [Requirement]

    struct Requirement: Sendable {
        let offset: Int
        let bytes: [UInt8]
    }

    /// The bytes that a file must have for this template, as far as the script says so up front.
    package var requiredBytes: [(offset: Int, bytes: [UInt8])] { requirements.map { ($0.offset, $0.bytes) } }

    /// Makes a template from a script.
    public init(name: String, source: String) {
        self.init(id: name, name: name, source: source, url: nil)
    }

    init(id: String, name: String, source: String, url: URL?) {
        self.id = id
        self.name = name
        self.source = source
        self.url = url
        metadata = Metadata(source: source)
        requirements = Self.requirements(in: source)
    }

    /// Finds the `requires` commands that run no matter what: those outside any other command, with plain arguments.
    ///
    /// Knowing them without running the script is what lets a library find the right template for a file. A script with a
    /// mistake in it has none; the mistake is reported when somebody runs it.
    private static func requirements(in source: String) -> [Requirement] {
        guard source.contains("requires"), let script = try? TclParser.parse(source) else { return [] }
        return script.commands.compactMap { command in
            let words = command.words.map { word -> String? in
                guard word.parts.count == 1, case .text(let value) = word.parts[0] else { return nil }
                return value.string
            }
            guard words.count == 3, words[0] == "requires", let offset = words[1].flatMap(TclValue.number)?.integer,
                let bytes = words[2].flatMap(HexText.bytes)
            else { return nil }
            return Requirement(offset: Int(clamping: offset), bytes: bytes)
        }
    }

    /// Whether the bytes are what the script requires, or `nil` if it does not say. Bytes that cannot be read are not.
    func accepts(_ bytes: ByteRope, at anchor: Int = 0) -> Bool? {
        guard !requirements.isEmpty else { return nil }
        return requirements.allSatisfy { requirement in
            let start = anchor.addingReportingOverflow(requirement.offset)
            guard !start.overflow, start.partialValue >= 0, requirement.bytes.count <= bytes.count - start.partialValue
            else { return false }
            let range = start.partialValue..<start.partialValue + requirement.bytes.count
            return (try? bytes.read(range)) == requirement.bytes
        }
    }

    // MARK: Running

    /// Runs the template and returns what it found.
    ///
    /// This never fails: if the script does, the result says why and holds what was found until then. The script runs
    /// on a thread of its own, and cancelling the task stops it.
    ///
    /// - Precondition: `anchor` is not negative, and not past the end of `bytes`.
    /// - Parameters:
    ///   - bytes: The document.
    ///   - anchor: Where in the document to start. The template sees this as position 0.
    ///   - fileName: The document's name, for scripts that ask.
    ///   - library: Where `include` looks for other templates.
    public func run(
        on bytes: ByteRope, at anchor: Int = 0, fileName: String = "", library: TemplateLibrary? = nil
    ) async -> TemplateResult {
        let isStopped = StopFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // The interpreter uses the stack for the script's own nesting, and the threads that Swift's tasks run
                // on have little of it, 512 KB. The limits in `TclInterpreter` and `TclExpression` are chosen for these
                // 64 MB, which are only reserved until they are used.
                let thread = Thread {
                    continuation.resume(
                        returning: evaluate(bytes, anchor, fileName, library, isStopped: { isStopped.value }))
                }
                thread.name = "Template \(name)"
                thread.stackSize = 64 << 20
                thread.qualityOfService = .userInitiated
                thread.start()
            }
        } onCancel: {
            isStopped.set()
        }
    }

    private func evaluate(
        _ bytes: ByteRope, _ anchor: Int, _ fileName: String, _ library: TemplateLibrary?,
        isStopped: @escaping () -> Bool
    ) -> TemplateResult {
        let host = TemplateHost(bytes: bytes, anchor: anchor, fileName: fileName) { library?.script(at: $0) }
        let interpreter = TclInterpreter(isCancelled: isStopped)
        host.install(in: interpreter)
        var problem: TemplateResult.Problem?
        do throws(Interruption) {
            try interpreter.evaluate(.string(source))
        } catch {
            switch error {
            case .failed(let failure):
                problem = .init(
                    message: failure.message, trace: failure.trace, isNotApplicable: host.isNotApplicable)
            case .stopped(let reason):
                problem = .init(message: reason, trace: reason, isNotApplicable: false)
            // At the top level, `return` ends the script, and there is nothing to break out of.
            case .returned, .brokeOff, .continued: break
            }
        }
        return TemplateResult(root: host.root, problem: problem, log: interpreter.output)
    }
}

/// A flag that one thread sets and another watches.
private final class StopFlag: Sendable {
    private let state = Mutex(false)

    var value: Bool { state.withLock { $0 } }

    func set() { state.withLock { $0 = true } }
}
