import Foundation
import HexFiendCore
import HexFiendModels
import Synchronization
import TestSupport
import Testing

@Suite struct FindModelTests {
    private func model(_ text: String, mode: HexEditor.Mode = .insert) -> (FindModel, HexEditor) {
        let editor = HexEditor(ByteRope(text.utf8), mode: mode)
        return (FindModel(editor: editor), editor)
    }

    private func text(_ editor: HexEditor) throws -> String {
        String(decoding: try editor.contents.bytes, as: UTF8.self)
    }

    @Test func `finds everything while you type`() async {
        let (find, _) = model("one two One")
        for pattern in ["o", "on", "one"] { find.pattern = pattern }
        #expect(find.progress == 0 && find.matches.isEmpty)
        await find.finish()
        #expect(find.matches == [0..<3, 8..<11] && find.progress == nil && find.problem == nil)
        find.ignoresCase = false
        await find.finish()
        #expect(find.matches == [0..<3])
        find.kind = .hex
        #expect(find.problem == .pattern(.notADigit("o")) && find.matches.isEmpty)
        find.pattern = "4F 6?"
        await find.finish()
        #expect(find.matches == [8..<10] && find.problem == nil)
        find.pattern = ""
        #expect(find.matches.isEmpty && find.progress == nil)
    }

    @Test func `goes round in both directions`() async {
        let (find, editor) = model("ab ab ab")
        find.pattern = "ab"
        await find.finish()
        #expect(find.current == nil)
        for expected in [0..<2, 3..<5, 6..<8, 0..<2] {
            let match = await find.next(.forward)
            #expect(match == expected)
            editor.select(match ?? 0..<0)
        }
        #expect(find.current == 0)
        for expected in [6..<8, 3..<5, 0..<2] {
            let match = await find.next(.backward)
            #expect(match == expected)
            editor.select(match ?? 0..<0)
        }
        find.pattern = "nowhere"
        #expect(await find.next(.forward) == nil)
    }

    @Test func `stays inside its scope, also when the document shrinks`() async {
        let (find, editor) = model("ab ab ab")
        find.pattern = "ab"
        find.scope = 2..<8
        await find.finish()
        #expect(find.matches == [3..<5, 6..<8])
        #expect(await find.next(.forward) == 3..<5)
        #expect(await find.next(.backward) == 6..<8)
        editor.replace(4..<8, with: [], named: "")
        find.refresh()
        await find.finish()
        #expect(find.matches.isEmpty)
        #expect(await find.next(.forward) == nil)
    }

    @Test func `replaces one and all`() async throws {
        let (find, editor) = model("ab ab ab")
        (find.pattern, find.replacement) = ("ab", "xyz")
        await find.finish()
        #expect(!find.replaceCurrent(named: "Replace"))
        editor.select(3..<5)
        #expect(find.replaceCurrent(named: "Replace"))
        #expect(try text(editor) == "ab xyz ab")
        #expect(await find.replaceAll(named: "Replace All"))
        #expect(try text(editor) == "xyz xyz xyz")
        #expect(find.progress != 1)
        #expect(await !find.replaceAll(named: "Replace All"))
    }

    @Test func `says what is wrong with the replacement`() async throws {
        let (find, editor) = model("ab ab", mode: .overwrite)
        (find.pattern, find.replacement) = ("ab", "x")
        await find.finish()
        editor.select(0..<2)
        #expect(!find.replaceCurrent(named: ""))
        #expect(find.problem == .lengthMustStay)
        #expect(await !find.replaceAll(named: ""))
        #expect(find.problem == .lengthMustStay)
        (find.encodingID, find.replacement) = (TextEncoding.ascii.id, "é")
        #expect(await !find.replaceAll(named: ""))
        #expect(find.problem == .replacementNotInEncoding(.ascii))
        (find.kind, find.pattern, find.replacement) = (.hex, "61", "6")
        #expect(await !find.replaceAll(named: ""))
        #expect(find.problem == .replacementIsNotHex)
        find.replacement = "41"
        #expect(await find.replaceAll(named: ""))
        #expect(try text(editor) == "Ab Ab")
    }

    @Test func `an edit wins over a replacement that is still going on`() async throws {
        /// Zeros that arrive only when the test says so.
        nonisolated final class SlowDisk: ByteSource {
            let count = 100
            let state = Mutex((isAsked: false, isReady: false))
            func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) {
                state.withLock { $0.isAsked = true }
                while !state.withLock({ $0.isReady }) { usleep(1000) }
            }
        }
        let disk = SlowDisk()
        let editor = HexEditor(ByteRope(disk))
        let find = FindModel(editor: editor)
        (find.kind, find.pattern, find.replacement) = (.hex, "00", "01 01")
        async let isReplaced = find.replaceAll(named: "")
        while !disk.state.withLock({ $0.isAsked }) { try await Task.sleep(for: .milliseconds(1)) }
        editor.type([1], named: "")
        disk.state.withLock { $0.isReady = true }
        #expect(await !isReplaced)
        #expect(editor.count == 101)
    }

    @Test func `a disk that fails is a problem and not an end`() async {
        final class Broken: ByteSource {
            let count = 100
            func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int) throws(ByteError) {
                throw ByteError(.read, .other("The disk is gone."))
            }
        }
        let find = FindModel(editor: HexEditor(ByteRope(Broken())))
        find.pattern = "a"
        await find.finish()
        #expect(find.problem == .reading(ByteError(.read, .other("The disk is gone."))) && find.progress == nil)
    }

    @Test func `lets go of the document when it stops`() async throws {
        let isReleased = try await isReleased {
            let editor = HexEditor(ByteRope(repeating: 0, count: 1 << 40))
            let find = FindModel(editor: editor)
            (find.kind, find.pattern) = (.hex, "01")
            // Longer than the pause before it starts.
            try await Task.sleep(for: .milliseconds(200))
            #expect(find.progress != nil)
            find.stop()
            return editor
        }
        #expect(isReleased)
    }
}
