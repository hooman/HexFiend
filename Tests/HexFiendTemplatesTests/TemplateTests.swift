import Foundation
import HexFiendCore
import HexFiendTemplates
import TestSupport
import Testing

@Suite struct TemplateTests {
    /// Runs a script and returns the entries it makes, one line each: `label=value @start+length`, indented by depth.
    private func entries(_ hex: String, _ script: String, at anchor: Int = 0) async throws -> [String] {
        let bytes = try #require(HexText.bytes(hex))
        let result = await Template(name: "Test", source: script).run(on: ByteRope(bytes), at: anchor)
        if let problem = result.problem { throw problem }
        func lines(_ node: TemplateNode, _ depth: Int) -> [String] {
            let place = "@\(node.range.lowerBound)+\(node.range.count)"
            let line = String(repeating: " ", count: depth) + (node.isSection ? "[\(node.label)]" : node.label)
            return ["\(line)=\(node.value) \(place)"] + node.children.flatMap { lines($0, depth + 1) }
        }
        return result.root.children.flatMap { lines($0, 0) }
    }

    private func problem(_ hex: String, _ script: String) async throws -> TemplateResult.Problem {
        let bytes = try #require(HexText.bytes(hex))
        return try #require(await Template(name: "Test", source: script).run(on: ByteRope(bytes)).problem)
    }

    @Test(arguments: [
        ("uint32 N", "N=4022250974 @0+4"),
        ("big_endian; uint32 N", "N=3735928559 @0+4"),
        ("uint32 -hex N", "N=0xEFBEADDE @0+4"),
        ("uint8 N", "N=222 @0+1"),
        ("byte N", "N=222 @0+1"),
        ("int8 N", "N=-34 @0+1"),
        ("int16 N", "N=-21026 @0+2"),
        ("big_endian; int32 N", "N=-559038737 @0+4"),
        ("uint24 N", "N=12496350 @0+3"),
        ("uint8_bits 7,6,5,4 N", "N=13 @0+1"),
        ("uint8_bits 0,1,2,3 N", "N=7 @0+1"),
        ("hex 4 N", "N=0xDEADBEEF @0+4"),
        ("hex eof N", "N=0xDEADBEEF @0+4"),
        ("bytes 2 N", "N= @0+2"),
        ("move 2; uint8 N", "N=190 @2+1"),
        ("goto -1; uint8 N", "N=239 @3+1"),
        ("entry N [len]", "N=4 @0+0"),
        ("entry N x 2", "N=x @0+2"),
        ("entry N x 2 1", "N=x @1+2"),
        ("uint8; entry N [pos]", "N=1 @1+0"),
        ("proc f v { return <$v> }; uint32 -hex -cmd f N", "N=<0xEFBEADDE> @0+4"),
        ("set a [uint32]; entry N $a", "N=4022250974 @4+0"),
        ("bytes 4; entry N [end]", "N=1 @4+0"),
        ("binary scan [bytes 2] H* h; entry N $h", "N=dead @2+0"),
    ]) func `reads a field`(script: String, expected: String) async throws {
        #expect(try await entries("DEADBEEF", script) == [expected])
    }

    @Test(arguments: [
        ("float N", "0000C03F", "N=1.5 @0+4"),
        ("float N", "CDCCCC3D", "N=0.100000001 @0+4"),
        ("double N", "000000000000F83F", "N=1.5 @0+8"),
        ("float16 N", "003E", "N=1.5 @0+2"),
        ("big_endian; bfloat16 N", "BFC0", "N=-1.5 @0+2"),
        ("float8_e4m3 N", "7E", "N=448 @0+1"),
        ("float8_e5m2 N", "7C", "N=inf @0+1"),
        ("big_endian; decimal64_dpd N", "A2300000000003D0", "N=-7.50 @0+8"),
        ("decimal128_bid N", "01000000000000000000000000003E30", "N=0.1 @0+16"),
        ("entry N [expr {[decimal128_bid] * 2}]", "01000000000000000000000000003E30", "N=0.2 @16+0"),
        ("uuid N", "00112233445566778899AABBCCDDEEFF", "N=33221100-5544-7766-8899-AABBCCDDEEFF @0+16"),
        ("big_endian; uuid N", "00112233445566778899AABBCCDDEEFF", "N=00112233-4455-6677-8899-AABBCCDDEEFF @0+16"),
        ("macdate N", "00000000", "N=1904-01-01 00:00:00 @0+4"),
        ("unixtime32 N", "00000000", "N=1970-01-01 00:00:00 @0+4"),
        ("unixtime32 -utcOffset 3600 N", "00000000", "N=1970-01-01 01:00:00 @0+4"),
        ("unixtime64 N", "0000000000000000", "N=1970-01-01 00:00:00 @0+8"),
        ("fatdate N", "215A", "N=2025-01-01 @0+2"),
        ("fattime N", "2F73", "N=14:25:30 @0+2"),
        ("ascii 4 N", "41420043", "N=AB @0+4"),
        ("utf16 4 N", "41004200", "N=AB @0+4"),
        ("str 3 utf8 N", "E282AC", "N=€ @0+3"),
        ("cstr utf8 N", "414200FF", "N=AB @0+3"),
        ("uleb128 N", "E58E26", "N=624485 @0+3"),
        ("sleb128 N", "C0BB78", "N=-123456 @0+3"),
        ("entry N [zlib_uncompress [bytes eof]]", "789C4B4C0600012600C5", "N=ac @10+0"),
    ]) func `reads other kinds of field`(script: String, hex: String, expected: String) async throws {
        #expect(try await entries(hex, script) == [expected])
    }

    @Test func `sections nest and cover what is in them`() async throws {
        let script = """
            section A {
                uint8 x
                section -collapsed B { uint16 y; sectionvalue v; sectionname C }
            }
            section D
            uint8 z
            endsection
            section Empty {}
            """
        #expect(
            try await entries("0102030405", script) == [
                "[A]= @0+3", " x=1 @0+1", " [C]=v @1+2", "  y=770 @1+2", "[D]= @3+1", " z=4 @3+1", "[Empty]= @4+0",
            ])
    }

    @Test func `an error in a section keeps what was found`() async throws {
        let template = Template(name: "Test", source: "section A {\n uint8 x\n uint32 y\n}")
        let result = await template.run(on: [7, 8])
        #expect(result.text == "A\n  x: 7")
        #expect(result.problem?.message == "Failed to read uint32 bytes")
    }

    @Test func `an error says where it happened`() async throws {
        let script = """
            proc parse_blah {} {
                section A {
                    section B {
                        error "Oops"
                    }
                }
            }
            if {[catch parse_blah]} { entry "Error" $errorInfo }
            """
        let expected = """
            Oops
                while executing
            "error "Oops""
                invoked from within
            "section B {
                        error "Oops"
                    }"
                invoked from within
            "section A {
                    section B {
                        error "Oops"
                    }
                }"
                (procedure "parse_blah" line 2)
                invoked from within
            "parse_blah"
            """
        #expect(try await entries("", script).last == "Error=\(expected) @0+0")
    }

    @Test(arguments: [
        ("uint32 -asdf N", "Unknown option -asdf"),
        ("macdate -hex N", "Unknown option -hex"),
        ("endsection", "No active section."),
        ("sectionname x", "No active section."),
        ("bytes 0", "Length must be greater than 0, but was 0."),
        ("bytes 100", "Failed to read 100 bytes"),
        ("uint8_bits 9 N", "Bit is out of range: 9"),
        ("uint8_bits 1,1 N", "Bit already used: 1"),
        ("uint8_bits 1,,2 N", "Invalid empty bit at index 1."),
        ("str 1 klingon N", "Unknown identifier klingon"),
        ("include nothing.tcl", "Include file not found: \"nothing.tcl\""),
        ("include ../../secret.tcl", "Include file not found: \"../../secret.tcl\""),
        ("hf_min_version_required 99.0", "This template needs Hex Fiend 99.0 or later."),
        ("color mauve", "Unknown color \"mauve\": must be one of yellow, green, blue, purple, pink, orange"),
        ("open /etc/passwd", "\"open\" is not available: templates cannot reach outside the document"),
        ("exec ls", "\"exec\" is not available: templates cannot reach outside the document"),
    ]) func `explains what is wrong`(script: String, message: String) async throws {
        let problem = try await problem("DEADBEEF", script)
        #expect(problem.message == message)
        #expect(!problem.isNotApplicable)
    }

    @Test func `says when it is for something else`() async throws {
        let problem = try await problem("DEADBEEF", "requires 1 \"AD BF\"")
        #expect(problem.isNotApplicable)
        #expect(problem.message == "Bytes at offset 1 do not match \"AD BF\"")
    }

    @Test func `starts at an anchor`() async throws {
        let script = "requires 0 BE; entry p [pos]; entry l [len]; uint8 N"
        #expect(try await entries("DEADBEEF", script, at: 2) == ["p=0 @2+0", "l=2 @2+0", "N=190 @2+1"])
    }

    @Test func `finds the smallest entry around a byte`() async throws {
        let result = await Template(name: "", source: "bytes 4 all; goto 0; section A { uint8 a; uint16 b }")
            .run(on: [1, 2, 3, 4])
        #expect(result.root.path(to: 1).map(\.label) == ["A", "b"])
        #expect(result.root.path(to: 3).map(\.label) == ["all"])
        #expect(result.root.path(to: 9).isEmpty)
    }

    @Test func `colours entries`() async throws {
        let result = await Template(name: "", source: "uint8 a; color green").run(on: [1])
        #expect(result.root.children.first?.tint == .green)
    }

    @Test(.timeLimit(.minutes(5))) func `stops when it is cancelled`() async {
        let task = Task { await Template(name: "", source: "while 1 {}").run(on: []) }
        task.cancel()
        #expect(await task.value.problem?.message == "The template was stopped.")
    }

    @Test func `survives endless recursion`() async throws {
        #expect(
            try await problem("", "proc f {} { f }; f").message == "too many nested evaluations (infinite loop?)")
    }
}

@Suite struct TemplateLibraryTests {
    /// The templates in this repository, which are also the ones in the app.
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Templates")
    static let library = TemplateLibrary(folders: [folder])

    @Test func `does without folders that do not exist`() {
        #expect(TemplateLibrary(folders: [URL(filePath: "/no/such/folder")]).templates.isEmpty)
    }

    @Test func `reads what a template says about itself`() {
        let source = """
            # A picture
            # .types = ( public.png, "p*g", "/^icon-\\d+/" );
            # .min_version_required = 2.17;

            # .hidden = true;
            """
        let metadata = Template(name: "", source: source).metadata
        #expect(metadata.types == ["public.png", "p*g", "/^icon-\\d+/"])
        #expect(metadata.minimumVersion == "2.17")
        #expect(!metadata.isHidden)
    }

    @Test(arguments: [
        ("picture.png", "89504E470D0A1A0A0000000D49484452", "Images/PNG.tcl"),
        ("no name", "89504E470D0A1A0A0000000D49484452", "Images/PNG.tcl"),
        ("a.out", "7F454C46020101000000000000000000", "Executables/ELF.tcl"),
        ("x.zip", "504B0304140000000000", "Archives/ZIP.tcl"),
    ]) func `finds the template for a file`(name: String, hex: String, expected: String) throws {
        let bytes = try #require(HexText.bytes(hex))
        let found = Self.library.templates(for: ByteRope(bytes), fileName: name)
        #expect(found.first?.id == expected)
    }

    /// Runs every template on something that begins as it wants and goes on at random.
    ///
    /// Almost all of them fail, as they should. What matters is how: never because the interpreter lacks something.
    @Test(arguments: library.templates.map(\.id)) func `understands every bundled template`(_ id: String) async throws {
        let template = try #require(Self.library[id])
        var generator = SeededGenerator(seed: 1)
        for _ in 0..<4 {
            var bytes = (0..<4096).map { _ in UInt8.random(in: 0...255, using: &generator) }
            for (offset, wanted) in template.requiredBytes where offset + wanted.count <= bytes.count {
                bytes.replaceSubrange(offset..<offset + wanted.count, with: wanted)
            }
            let result = await template.run(on: ByteRope(bytes), fileName: "test", library: Self.library)
            let message = result.problem?.message ?? ""
            let signs = [
                "invalid command name", "subcommand", "syntax error", "bareword", "wrong # args", "bad option",
            ]
            #expect(!signs.contains { message.contains($0) }, "\(result.problem?.trace ?? "")")
        }
    }
}
