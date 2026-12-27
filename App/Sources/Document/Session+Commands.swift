import AppKit
import HexFiend

/// The menu commands that take more than a line.
extension Session {
    /// What to do with the selected bytes before they become a document of their own.
    enum Decoding {
        case none, base64, hex, deflate
    }

    /// Bytes to decode in memory. More than this is hardly text that someone has selected.
    private static let decodingLimit = 256 << 20

    /// Makes a new document from the selection.
    func extract(_ decoding: Decoding) {
        let range = editor.selection.bounds
        let part = editor.contents[range]
        let name =
            "\(fileName.isEmpty ? String(localized: "Untitled") : fileName) \(style.text(forOffset: range.lowerBound))"
        guard decoding != .none else { return Opener.makeDocument(part, name: name) }
        guard part.count <= Self.decodingLimit, let bytes = try? part.read(0..<part.count) else {
            return NSSound.beep()
        }
        let result: [UInt8]? =
            switch decoding {
            case .none: bytes
            case .base64: Base64.decode(bytes)
            case .hex: HexText.bytes(String(decoding: bytes, as: UTF8.self))
            case .deflate: Self.decompress(bytes)
            }
        guard let result, !result.isEmpty else {
            let alert = NSAlert()
            alert.messageText = String(localized: "The selection cannot be decoded.")
            alert.informativeText = String(
                localized:
                    "Select all of the encoded bytes, starting with the first one. The result can have up to 1 GB.")
            alert.runModal()
            return
        }
        Opener.makeDocument(ByteRope(result), name: name)
    }

    /// Tries the wrappers from the one that is easiest to recognize to the one that has nothing to recognize.
    private static func decompress(_ bytes: [UInt8]) -> [UInt8]? {
        for wrapper in [Inflate.Wrapper.gzip, .zlib, .none] {
            if let result = Inflate.decompress(bytes, wrapper: wrapper, limit: 1 << 30) { return result }
        }
        return nil
    }

    func copyOffset() {
        NSPasteboard.general.clearContents()
        let offset = editor.selection.bounds.lowerBound + style.firstOffset
        NSPasteboard.general.setString("0x" + String(offset, radix: 16, uppercase: true), forType: .string)
    }

    /// Looks for more of what is selected.
    func findSelection() {
        let range = editor.selection.bounds
        guard range.count <= 4096, let bytes = try? editor.contents.read(range) else { return NSSound.beep() }
        let text = style.encoding.string(bytes)
        // Text is easier to read, as long as it stands for the same bytes.
        let isText = view?.activeColumn == .text && style.encoding.encode(text) == bytes
        find.kind = isText ? .text : .hex
        if isText { (find.encodingID, find.ignoresCase) = (style.encoding.id, false) }
        find.pattern = isText ? text : HexText.string(bytes, separator: " ")
        if bar == .none { bar = .find }
    }

    func askForFirstOffset() {
        let answer = ask(
            "Which offset does the first byte have?",
            details:
                "For a part of something larger, such as a dump of memory. This changes the numbers that you see, not the file.",
            prompt: "0x0")
        guard let answer else { return }
        guard let first = OffsetExpression.evaluate(answer.isEmpty ? "0" : answer, here: 0, end: 0),
            first.magnitude <= Self.highestFirstOffset
        else {
            return NSSound.beep()
        }
        firstOffset = first
    }

    func fill() {
        let answer = ask(
            "What should fill the selection?", details: "Hexadecimal bytes, repeated as often as needed.", prompt: "00")
        guard let answer else { return }
        guard let bytes = HexText.bytes(answer.isEmpty ? "00" : answer), !bytes.isEmpty else { return NSSound.beep() }
        editor.fillSelection(with: bytes, named: String(localized: "Fill"))
    }

    /// Goes to the next bytes that are not saved yet.
    func goToEdit(_ direction: HexEditor.Direction) {
        let edits = editor.contents.editedRanges(in: 0..<editor.count).ranges
        let start = editor.selection.bounds.lowerBound
        let next =
            direction == .forward
            ? edits.first { $0.lowerBound > start } ?? edits.first : edits.last { $0.lowerBound < start } ?? edits.last
        if let next { go(to: next) } else { NSSound.beep() }
    }
}
