import HexFiendCore
import HexFiendTemplates
import TestSupport
import Testing

// Templates and the files they read come from strangers. Each of these once crashed the app, hung it, or gave a wrong
// answer without a word; now each ends with a message or the right answer.

// The time limits catch a script that never ends. They count the time a test waits for a free thread as well, so they are
// longer than a run of all tests takes on a busy Mac in CI (2 minutes, December 2026). One script at a time, because each
// is as expensive as we allow, and side by side they would mostly wait for each other.
@Suite(.serialized) struct HostileTests {
    private func run(_ script: String, on bytes: ByteRope = ByteRope(repeating: 0, count: 64)) async -> TemplateResult {
        await Template(name: "Hostile", source: script).run(on: bytes)
    }

    private static let deep = 100_000

    @Test(
        .timeLimit(.minutes(5)),
        arguments: [
            ("goto 9223372036854775807; uint8 a", "Failed to read"),
            ("goto -9223372036854775808; bytes eof x", "Failed to read"),
            ("requires 9223372036854775807 00", "do not match"),
            ("lrepeat 9223372036854775807 a b", "bad count"),
            ("lrepeat 9223372036854775807", "bad count"),
            ("format %*d -9223372036854775808 1", "too wide"),
            ("format %99999999999999999999d 1", "too wide"),
            ("binary scan abc a99999999999999999999 v", "too long"),
            ("return -code 99999999999999999999 x", "bad completion code"),
            ("clock scan \"9000000000000000000-01-01\"", "out of range"),
            ("uplevel -9223372036854775808 x", "bad level"),
            ("set x {}; lset x [lrepeat 1000000 0] v", "nested too deeply"),
            ("dict set d {*}[lrepeat 100000 a] v", "missing value"),
            ("set x a; while 1 {append x $x}", "too long"),
            ("set x a; while 1 {lappend x {*}$x}", "too long"),
            ("proc f {} {expr {[f]+1+1+1}}; f", "too many nested evaluations"),
            ("set x [expr {1 << 126}]; expr {-(-$x - $x)}", "too large"),
            ("set x [expr {1 << 126}]; incr x $x", "too large"),
        ])
    func `is refused with a message`(script: String, expected: String) async {
        let message = await run(script).problem?.message
        #expect(message?.contains(expected) == true, "\(message ?? "no problem")")
    }

    /// Behind the end, `eof` stands for nothing at all, which is there everywhere. That is no reason to read at such a place.
    @Test(arguments: [
        "bytes eof", "hex eof", "ascii eof", "utf16 eof", "str eof utf8", "uint8", "uleb128", "sleb128", "cstr utf8",
    ])
    func `nothing is read outside the file`(command: String) async {
        for place in ["goto 65", "goto 4000000000", "move 65", "goto -65"] {
            let message = await run("\(place)\n\(command) x").problem?.message
            #expect(message?.contains("Failed to read") == true, "\(place): \(message ?? "no problem")")
        }
    }

    /// The header says that the program starts behind the end of the file.
    @Test func `a broken program is refused by our own template`() async throws {
        let template = try #require(TemplateLibraryTests.library["Executables/EXE.tcl"])
        var file = [UInt8](repeating: 0, count: 64)
        file.replaceSubrange(0..<2, with: Array("MZ".utf8))
        file.replaceSubrange(8..<10, with: [0xFF, 0xFF])
        let result = await template.run(
            on: ByteRope(file), fileName: "broken.exe", library: TemplateLibraryTests.library)
        #expect(result.problem?.message.contains("Failed to read") == true)
        #expect(result.root.children.first?.label == "Header")
    }

    /// With its type spelled out, because Swift 6.4 takes too long to find it inside `@Test`.
    private static let nested: [String] = [
        String(repeating: "[", count: deep),
        "set a " + String(repeating: "$a(", count: deep),
        "expr {" + String(repeating: "[", count: deep) + "}",
        "expr {1" + String(repeating: "+1", count: deep) + "}",
        "expr {1" + String(repeating: "**1", count: deep) + "}",
    ]

    @Test(.timeLimit(.minutes(5)), arguments: nested)
    func `nesting without end is refused`(script: String) async {
        #expect(await run(script).problem != nil)
        // This one is parsed for its requirements, on whatever thread that happens.
        #expect(Template(name: "", source: "requires 0 00\n" + script).name.isEmpty)
    }

    @Test(arguments: [
        ("string match {[ab} a", "1"), ("string last a abc -9223372036854775808", "-1"),
        ("lreplace {a b} 0 9223372036854775807", ""), ("format %.*s -1 abc", "abc"),
        ("switch -5 {-5 {format yes}}", "yes"), ("binary scan abc x3X*a1 v; set v", "a"),
        ("string length [encoding convertto ascii aéb]", "3"), ("catch {binary decode hex zz}", "1"),
        ("catch {regexp -start 1 a ab}", "1"), ("catch {clock format 0 -timezone :Europe/Berlin}", "1"),
        ("string map -nocase {A x} bab", "bxb"),
    ])
    func `gives the right answer`(script: String, expected: String) async {
        let result = await run("entry Result [\(script.replacing("; ", with: "\n"))]")
        #expect(result.problem == nil)
        #expect(result.root.children.first?.value == expected)
    }

    @Test func `a number too long for a script is not a crash`() async {
        let bytes = ByteRope([UInt8](repeating: 0xFF, count: 18) + [3])
        #expect(await run("uleb128 Size", on: bytes).problem != nil)
    }

    @Test func `lists nested thousands deep are still lists`() async {
        let result = await run(
            """
            set x end
            for {set i 0} {$i < 3000} {incr i} {set x [list $x a]}
            for {set i 0} {$i < 3000} {incr i} {set x [lindex $x 0]}
            entry Result $x
            """)
        #expect(result.root.children.first?.value == "end")
    }

    @Test func `lets go of the document afterwards`() async throws {
        /// Stands for a file. As long as it is alive, its disk cannot be ejected.
        final class Source: ByteSource {
            let count = 64
            func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {}
        }
        let isReleased = try await isReleased {
            let source = Source()
            #expect(await run("uint8 a\nerror stop", on: ByteRope(source)).problem != nil)
            return source
        }
        #expect(isReleased)
    }
}
