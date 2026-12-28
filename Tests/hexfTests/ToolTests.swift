import Foundation
import Testing

/// Runs the tool like a person in Terminal does.
@Suite struct ToolTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hexf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ name: String, _ contents: String) throws -> String {
        let url = folder.appending(path: name)
        try Data(contents.utf8).write(to: url)
        return url.path
    }

    /// Where the tests were built, and the tool with them: not always `.build/debug`.
    private static var products: URL {
        #if os(macOS)
            final class InTheseTests {}
            return Bundle(for: InTheseTests.self).bundleURL.deletingLastPathComponent()
        #else
            return Bundle.main.bundleURL
        #endif
    }

    private func hexf(_ arguments: String...) throws -> (output: String, code: Int32) {
        let process = Process()
        process.executableURL = Self.products.appending(path: "hexf")
        process.arguments = arguments
        let pipe = Pipe()
        (process.standardOutput, process.standardError) = (pipe, pipe)
        try process.run()
        let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (String(decoding: output, as: UTF8.self), process.terminationStatus)
    }

    @Test func `dumps a range`() throws {
        let result = try hexf("dump", "--range", "4:8", try file("a", "0123Swift"))
        #expect(result.output.contains("53 77 69 66") || result.output.contains("53776966"))
        #expect(!result.output.contains("30"))
        #expect(result.code == 0)
    }

    @Test func `finds like grep`() throws {
        let path = try file("a", "one two one")
        #expect(try hexf("find", "--count", "one", path).output.contains("2"))
        #expect(try hexf("find", "three", path).code == 1)
        #expect(try hexf("find", "--regex", "t.o", path).code == 0)
        #expect(try hexf("find", "--regex", "(", path).code == 2)
    }

    @Test func `compares like diff`() throws {
        let left = try file("a", "The same start, and an end")
        #expect(try hexf("diff", left, left).code == 0)
        #expect(try hexf("diff", left, try file("b", "The same start, and another end")).code == 1)
    }

    @Test func `applies a template of its own`() throws {
        _ = try file("Pair.tcl", "uint8 First; uint8 -hex Second")
        let result = try hexf("template", "--templates", folder.path, "Pair.tcl", try file("a", "AB"))
        #expect(result.output.contains("First: 65"))
        #expect(result.output.contains("Second: 0x42"))
    }

    @Test func `says what is wrong`() throws {
        let result = try hexf("dump", "/no/such/file")
        #expect(result.output.contains("/no/such/file"))
        #expect(result.code == 2)
    }

    @Test func `understands the usual ways to write an option`() throws {
        let path = try file("a", "one two ONE")
        #expect(try hexf("dump", "--columns=4", path).output == hexf("dump", "-c", "4", path).output)
        #expect(try hexf("find", "-in", "one", path).output == hexf("find", "-i", "-n", "one", path).output)
        #expect(try hexf("find", "-iq", "one", path).output.contains("no option -q"))
        #expect(try hexf("find", "--count=2", "one", path).code == 2)
        #expect(try hexf("dump", "--columns=", path).code == 2)
        #expect(try hexf("find", "--", "-in", path).code == 1)
    }

    @Test func `refuses options that would do nothing`() throws {
        let path = try file("a", "one two one")
        #expect(try hexf("find", "--hex", "--ignore-case", "41", path).code == 2)
        #expect(try hexf("find", "--regex", "--encoding", "utf-8", "a", path).code == 2)
        #expect(try hexf("template", "--templates", folder.path + "/missing", "list").code == 2)
        #expect(try hexf("inspect", path, "end").code == 2)
        #expect(try hexf("dump", "--columns", "9223372036854775807", path).code == 2)
    }

    @Test func `has the version of the app`() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let settings = try FileManager.default.subpathsOfDirectory(atPath: root.appending(path: "App").path)
            .filter { $0.hasSuffix(".xcconfig") || $0.hasSuffix(".pbxproj") }
            .map { try String(contentsOf: root.appending(path: "App/\($0)"), encoding: .utf8) }.joined()
        let version = try hexf("--version").output.split(whereSeparator: \.isWhitespace).last ?? ""
        #expect(settings.contains("MARKETING_VERSION = \(version)"))
    }

    @Test func `explains one place`() throws {
        let path = try file("a", "AB")
        #expect(try hexf("inspect", path).output.contains("16961"))
        #expect(try hexf("inspect", "--big-endian", path).output.contains("16706"))
        #expect(try hexf("inspect", path, "x").output.contains("is not an offset"))
    }

    @Test func `finds a template in every way`() throws {
        let path = try file("a.pair", "AB")
        let template = try file("Pair.tcl", "requires 0 4142\nuint8 First\nuint8 Second\nuint8 Third")
        #expect(try hexf("template", "--templates", folder.path, "list").output.contains("Pair.tcl"))
        for name in ["auto", "pair", template] {
            let result = try hexf("template", "--templates", folder.path, name, path)
            #expect(result.output.contains("Second: 66"))
            // What it found is shown, and that there was more to find is not hidden.
            #expect(result.output.contains("Failed to read uint8 bytes"))
            #expect(result.code == 1)
        }
        #expect(try hexf("template", "--templates", folder.path, "auto", try file("b", "")).code == 2)
        #expect(try hexf("template", "missing", path).code == 2)
    }
}
