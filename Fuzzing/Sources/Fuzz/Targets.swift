import Foundation
import HexFiendCore
import HexFiendTemplates

/// Each place where something from a stranger comes in. Where there is a simple way to know the right answer, a target
/// compares with it; the others only must not crash, hang or use memory without end.
enum Target: String, CaseIterable {
    /// Compressed data in a file.
    case inflate
    /// Edits, compared with the same edits to an array.
    case rope
    /// Bytes to find, compared with looking at each place.
    case bytes
    /// Regular expressions, which can come from a shortcut.
    case regex
    /// Text that a person or a link gives: offsets, hexadecimal digits, Base64.
    case text
    /// Numbers, dates and characters in a file, in every form that the inspector knows.
    case values
    /// Two files, whose differences must turn one into the other.
    case comparison
    /// A template from the internet.
    case script
    /// A file from the internet, explained by our own templates.
    case file

    func run(_ input: Input) {
        switch self {
        case .inflate: fuzzInflate(input)
        case .rope: fuzzRope(input)
        case .bytes: fuzzBytes(input)
        case .regex: fuzzRegex(input)
        case .text: fuzzText(input)
        case .values: fuzzValues(input)
        case .comparison: fuzzComparison(input)
        case .script: fuzzScript(input)
        case .file: fuzzFile(input)
        }
    }
}

private func fuzzInflate(_ input: Input) {
    let limit = 1 << 20
    for wrapper in [Inflate.Wrapper.zlib, .gzip, .none] {
        guard let result = Inflate.decompress(input.bytes, wrapper: wrapper, limit: limit) else { continue }
        precondition(result.count <= limit, "The limit was not kept.")
    }
}

private func fuzzRope(_ input: Input) {
    var input = input
    var (rope, expected) = (ByteRope(), [UInt8]())
    var versions: [(ByteRope, [UInt8])] = []
    while !input.bytes.isEmpty {
        let start = Int(input.byte()) * (expected.count + 1) / 256
        let end = start + Int(input.byte()) * (expected.count - start + 1) / 256
        let choice = input.byte()
        let new: (ByteRope, [UInt8])
        if choice < 128 {
            let bytes = [UInt8](repeating: choice, count: Int(choice % 32))
            new = (ByteRope(bytes), bytes)
        } else {
            // Part of an earlier version, as with copy and paste.
            new = versions.isEmpty ? ([], []) : versions[Int(choice) % versions.count]
        }
        guard expected.count + new.1.count < 1 << 16 else { break }
        rope.replaceSubrange(start..<end, with: new.0)
        expected.replaceSubrange(start..<end, with: new.1)
        versions.append((rope, expected))
        precondition(rope.count == expected.count, "The count is wrong.")
    }
    for (rope, expected) in versions.suffix(8) {
        precondition((try? rope.read(0..<rope.count)) == expected, "An edit changed the wrong bytes.")
    }
}

private func fuzzBytes(_ input: Input) {
    var input = input
    let pattern = input.part()
    guard !pattern.isEmpty, pattern.count <= input.bytes.count else { return }
    let bytes = input.bytes
    let expected = (0...bytes.count - pattern.count).first { bytes[$0..<$0 + pattern.count].elementsEqual(pattern) }
    let found = wait { try await ByteSearch(bytes: pattern).firstMatch(in: ByteRope(bytes)) }
    precondition((try? found.get())?.lowerBound == expected, "The first match is elsewhere.")
}

private func fuzzRegex(_ input: Input) {
    var input = input
    let ignoresCase = input.byte() & 1 == 1
    guard let search = try? ByteSearch(regex: input.text(), ignoringCase: ignoresCase) else { return }
    let rope = ByteRope(input.bytes)
    _ = wait {
        var end = 0
        for try await update in search.matches(in: rope) {
            for match in update.matches {
                precondition(match.lowerBound >= end && match.upperBound <= rope.count, "Matches overlap.")
                end = match.upperBound
            }
        }
    }
}

private func fuzzText(_ input: Input) {
    let text = String(decoding: input.bytes, as: UTF8.self)
    for defaultsToHex in [false, true] {
        _ = OffsetExpression.evaluate(text, here: 0x1000, end: .max, defaultsToHex: defaultsToHex)
    }
    if let bytes = HexText.bytes(text) {
        precondition(HexText.bytes(HexText.string(bytes)) == bytes, "The digits changed.")
    }
    precondition(Base64.decode(Base64.encode(input.bytes).utf8) == input.bytes, "Base64 lost something.")
    _ = Base64.decode(input.bytes)
    _ = try? ByteSearch(hex: text)
    for encoding in TextEncoding.all { _ = encoding.encode(text) }
    for kind in Inspection.allCases { _ = kind.write(text, isBigEndian: true) }
    _ = Template(name: "", source: text).metadata
}

private func fuzzValues(_ input: Input) {
    let bytes = input.bytes
    for kind in Inspection.allCases {
        for isBigEndian in [false, true] { _ = kind.read(bytes, isBigEndian: isBigEndian) }
    }
    _ = TextEncoding.guess(for: bytes)
    for encoding in TextEncoding.all {
        var index = 0
        while index < bytes.count {
            let length = encoding.decode(bytes, at: index).length
            precondition(length > 0 && index + length <= bytes.count, "A character ends outside the bytes.")
            index += length
        }
    }
    for format in CopyFormat.allCases { _ = format.text(for: bytes) }
}

private func fuzzComparison(_ input: Input) {
    var input = input
    // The fuzzer's inputs are short, and the comparison starts with blocks of 4096. So each byte stands for many.
    let scale = Int(input.byte() % 64) + 1
    let parts = [input.part(), input.bytes].map { part in
        part.enumerated().flatMap { index, byte in (0..<scale).map { byte &+ UInt8(truncatingIfNeeded: $0 * 31) } }
    }
    let (left, right) = (parts[0], parts[1])
    for alignment in ByteComparison.Alignment.allCases {
        let work = wait { try await ByteComparison(of: ByteRope(left), and: ByteRope(right), alignment: alignment) }
        guard let comparison = try? work.get() else { fatalError("Bytes in memory can always be read.") }
        // Take what is equal from the left and what differs from the right: that must be the right side.
        var (result, position) = ([UInt8](), 0)
        for difference in comparison.differences {
            result += left[position..<difference.left.lowerBound]
            result += right[difference.right]
            position = difference.left.upperBound
        }
        precondition(result + left[position...] == right, "The differences do not explain the right side.")
    }
}

/// Runs a template, and stops it like a person would who has waited too long.
private func run(_ template: Template, on bytes: [UInt8]) {
    _ = wait {
        let work = Task { await template.run(on: ByteRope(bytes), fileName: "a.bin", library: library) }
        let watch = Task {
            try await Task.sleep(for: .milliseconds(300))
            work.cancel()
        }
        let result = await work.value
        watch.cancel()
        _ = result.root.text()
    }
}

private func fuzzScript(_ input: Input) {
    run(Template(name: "Fuzz", source: String(decoding: input.bytes, as: UTF8.self)), on: Array(0...255))
}

private let library = TemplateLibrary(
    folders: ProcessInfo.processInfo.environment["FUZZ_TEMPLATES"].map { [URL(filePath: $0)] } ?? [])

private func fuzzFile(_ input: Input) {
    guard !library.templates.isEmpty else { fatalError("FUZZ_TEMPLATES must be the folder with the templates.") }
    let suitable = library.templates(for: ByteRope(input.bytes), fileName: "a.bin")
    // Most inputs suit no template. The last byte chooses one, so that the first ones can be what a format requires.
    let choice = library.templates[Int(input.bytes.last ?? 0) % library.templates.count]
    for template in suitable.isEmpty ? [choice] : suitable { run(template, on: input.bytes) }
}
