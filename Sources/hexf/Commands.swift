internal import Foundation
internal import HexFiendCore
internal import HexFiendTemplates

/// The commands that work without the app.
///
/// Scripts call these, so they must be honest: the exit status is 0 only if everything was done, 1 for “no” (nothing found,
/// files differ, a template failed) and 2 for a mistake, as with `grep` and `diff`.
enum Commands {
    private static func open(_ path: String) throws(Failure) -> ByteRope {
        do {
            // “-” is what comes through the pipe, as everywhere.
            return path == "-"
                ? ByteRope(try FileHandle.standardInput.readToEnd() ?? Data()) : try ByteRope(contentsOf: path)
        } catch {
            throw Failure(error)
        }
    }

    /// Reads an offset. One outside the file becomes the nearest one inside, as in a range such as `0x1000:0x2000`.
    private static func offset(_ text: String, in rope: ByteRope) throws(Failure) -> Int {
        guard let offset = OffsetExpression.evaluate(text, here: 0, end: rope.count) else {
            throw Failure("“\(text)” is not an offset")
        }
        return min(max(offset, 0), rope.count)
    }

    private static func range(_ text: String?, in rope: ByteRope) throws(Failure) -> Range<Int> {
        guard let text else { return 0..<rope.count }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { throw Failure("a range looks like 0x10:0x20") }
        let start = parts[0].isEmpty ? 0 : try offset(parts[0], in: rope)
        let end = parts[1].isEmpty ? rope.count : try offset(parts[1], in: rope)
        guard start <= end else { throw Failure("the range “\(text)” ends before it starts") }
        return start..<end
    }

    private static func hex(_ offset: Int) -> String {
        let digits = String(offset, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 8 - digits.count)) + digits
    }

    // MARK: Printing

    static func dump(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let rangeText = try arguments.takeOption("--range", "-r")
        let columns = try arguments.takeCount("--columns", "-c", limit: 4096) ?? 16
        let encoding = try arguments.takeEncoding() ?? .ascii
        let rope = try open(arguments.takeValue("a file"))
        try arguments.finish()
        let range = try range(rangeText, in: rope)
        do {
            // A few thousand lines at a time, to keep the memory and the number of system calls small.
            for start in stride(from: range.lowerBound, to: range.upperBound, by: columns * 4096) {
                let bytes = try rope.read(start..<min(start + columns * 4096, range.upperBound))
                var text = ""
                for line in stride(from: 0, to: bytes.count, by: columns) {
                    let row = Array(bytes[line..<min(line + columns, bytes.count)])
                    let digits = HexText.string(row, separator: " ").padding(
                        toLength: columns * 3, withPad: " ", startingAt: 0)
                    text += "\(hex(start + line))  \(digits) \(printable(row, encoding))\n"
                }
                try FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
            }
        } catch {
            throw Failure(error)
        }
        return 0
    }

    private static func printable(_ bytes: [UInt8], _ encoding: TextEncoding) -> String {
        var (text, index) = ("", 0)
        while index < bytes.count {
            let decoded = encoding.decode(bytes, at: index)
            let shown = decoded.character.flatMap { character in
                character.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control } ? character : nil
            }
            text += String(shown ?? ".") + String(repeating: ".", count: decoded.length - 1)
            index += decoded.length
        }
        return text
    }

    static func inspect(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let isBigEndian = arguments.takeFlag("--big-endian", "-b")
        let rope = try open(arguments.takeValue("a file"))
        let start = try arguments.takeValue().map { text throws(Failure) in try offset(text, in: rope) } ?? 0
        try arguments.finish()
        guard start < rope.count else { throw Failure("there is nothing at \(hex(start)), the end of the file") }
        let bytes: [UInt8]
        do {
            bytes = try rope.read(start..<min(start + Inspection.longest, rope.count))
        } catch {
            throw Failure(error)
        }
        for kind in Inspection.allCases {
            guard let reading = kind.read(bytes, isBigEndian: isBigEndian) else { continue }
            print(kind.rawValue.padding(toLength: 14, withPad: " ", startingAt: 0), reading.text)
        }
        return 0
    }

    // MARK: Searching

    static func find(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let isHex = arguments.takeFlag("--hex", "-x")
        let isRegex = arguments.takeFlag("--regex", "-E")
        let ignoresCase = arguments.takeFlag("--ignore-case", "-i")
        let onlyCounts = arguments.takeFlag("--count", "-n")
        let limit = try arguments.takeCount("--max", "-m") ?? .max
        let encoding = try arguments.takeEncoding()
        // An option that would do nothing means that somebody expects something else.
        guard !isHex || !isRegex else { throw Failure("--hex and --regex exclude each other") }
        guard !isHex || !ignoresCase else { throw Failure("--ignore-case makes no sense with --hex") }
        guard encoding == nil || !isHex && !isRegex else { throw Failure("--encoding is only for text") }
        let pattern = try arguments.takeValue("a pattern")
        let paths = try arguments.takeRest()
        guard !paths.isEmpty else { throw Failure("a file is missing; see hexf --help") }

        var total = 0
        do {
            let search =
                if isHex {
                    try ByteSearch(hex: pattern)
                } else if isRegex {
                    try ByteSearch(regex: pattern, ignoringCase: ignoresCase)
                } else {
                    try ByteSearch(text: pattern, encoding: encoding ?? .utf8, ignoringCase: ignoresCase)
                }
            for path in paths {
                let prefix = paths.count > 1 ? "\(path):" : ""
                var count = 0
                search: for try await update in search.matches(in: try open(path)) {
                    for match in update.matches {
                        guard count < limit else { break search }
                        count += 1
                        if !onlyCounts { print("\(prefix)\(hex(match.lowerBound))+\(match.count)") }
                    }
                }
                if onlyCounts { print("\(prefix)\(count)") }
                total += count
            }
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure(error)
        }
        return total > 0 ? 0 : 1
    }

    static func diff(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let isFixed = arguments.takeFlag("--fixed")
        let left = try open(arguments.takeValue("the first file"))
        let right = try open(arguments.takeValue("the second file"))
        try arguments.finish()
        do {
            let comparison = try await ByteComparison(of: left, and: right, alignment: isFixed ? .fixed : .shifting)
            for difference in comparison.differences {
                print("\(hex(difference.left.lowerBound)) \(hex(difference.right.lowerBound))")
                try show("- ", left, difference.left)
                try show("+ ", right, difference.right)
            }
            return comparison.differences.isEmpty ? 0 : 1
        } catch {
            throw Failure(error)
        }
    }

    /// Prints the beginning of a range, enough to see what it is.
    private static func show(_ mark: String, _ rope: ByteRope, _ range: Range<Int>) throws {
        guard !range.isEmpty else { return }
        let shown = range.prefix(16)
        let bytes = try rope.read(shown)
        let rest = range.count > shown.count ? " … \(range.count) bytes" : ""
        print("\(mark)\(HexText.string(bytes, separator: " "))\(rest)")
    }

    // MARK: Templates

    static func template(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let extra = try arguments.takeOption("--templates").map { URL(filePath: $0) }
        // A library does not mind if a folder is missing, but somebody who named one does.
        if let extra, !FileManager.default.fileExists(atPath: extra.path) {
            throw Failure("there is no folder “\(extra.path)”")
        }
        let library = TemplateLibrary(folders: [extra].compactMap(\.self) + AppLink.templateFolders)
        let name = try arguments.takeValue("a template")
        if name == "list" {
            try arguments.finish()
            for template in library.templates { print(template.id) }
            return 0
        }
        let path = try arguments.takeValue("a file")
        try arguments.finish()
        let rope = try open(path)
        let fileName = URL(filePath: path).lastPathComponent
        let template = try find(name, in: library, for: rope, fileName: fileName)
        let result = await template.run(on: rope, fileName: fileName, library: library)
        if !result.text.isEmpty { print(result.text) }
        guard let problem = result.problem else { return 0 }
        FileHandle.standardError.write(Data("hexf: \(template.name): \(problem.trace)\n".utf8))
        return 1
    }

    /// Finds a template by its path in the library, its name, or as a file.
    private static func find(
        _ name: String, in library: TemplateLibrary, for rope: ByteRope, fileName: String
    ) throws(Failure) -> Template {
        if name == "auto" {
            guard let best = library.templates(for: rope, fileName: fileName).first else {
                throw Failure("no template suits this file")
            }
            return best
        }
        let known = library[name] ?? library.templates.first { $0.name.lowercased() == name.lowercased() }
        if let known { return known }
        guard let source = try? Data(contentsOf: URL(filePath: name)) else {
            throw Failure("there is no template “\(name)”; see hexf template list")
        }
        return Template(
            name: URL(filePath: name).deletingPathExtension().lastPathComponent,
            source: String(decoding: source, as: UTF8.self))
    }
}
