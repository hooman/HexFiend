import HexFiendCore
import TestSupport
import Testing

/// Edits at random, step by step beside a model that is too simple to be wrong.
@MainActor
@Suite struct EditingSessionTests {
    /// The document as a plain array, in which each byte also has a name that it keeps for as long as it exists.
    private struct Model {
        var bytes: [UInt8]
        var names: [Int]
        var nextName: Int

        init(_ bytes: [UInt8]) {
            self.bytes = bytes
            names = Array(bytes.indices)
            nextName = bytes.count
        }

        /// Overwriting keeps the names, as it keeps the bookmarks.
        mutating func replace(_ range: Range<Int>, with new: [UInt8]) {
            bytes.replaceSubrange(range, with: new)
            guard range.count != new.count else { return }
            names.replaceSubrange(range, with: nextName..<nextName + new.count)
            nextName += new.count
        }

        mutating func remove(_ ranges: RangeSet<Int>) {
            for range in ranges.ranges.reversed() { replace(range, with: []) }
        }
    }

    private enum Step: CaseIterable {
        case select, add, move, type, digit, delete, paste, fill, replace, replaceAll, bookmark, mode, undo
    }

    @Test(arguments: 0..<40) func `does what a plain array does`(seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        let start = random.bytes(Int.random(in: 0...40, using: &random))
        let editor = HexEditor(ByteRope(start))
        var model = Model(start)
        // What undo has to bring back, with the model from the same moment.
        var past: [(state: HexEditor.State, model: Model)] = []
        var change: HexEditor.Change?
        editor.onChange = { change = $0 }
        var wasTyping = false

        for number in 0..<300 {
            let step = try #require(Step.allCases.randomElement(using: &random))
            let (before, modelBefore) = (editor.state, model)
            let (selection, mode) = (editor.selection, editor.mode)
            let first = selection.bounds.lowerBound
            let new = random.bytes(Int.random(in: 1...6, using: &random))
            let count = model.bytes.count
            let ends = [Int.random(in: 0...count, using: &random), Int.random(in: 0...count, using: &random)].sorted()
            let range = ends[0]..<ends[1]
            var keepsNames = true
            change = nil

            switch step {
            case .select: editor.select(range)
            case .add:
                var sum = selection
                sum.add(range)
                editor.select(sum)
            case .move: editor.moveCaret(by: .random(in: -9...9, using: &random), extending: .random(using: &random))
            case .type:
                if mode == .insert {
                    model.remove(selection.ranges)
                    model.replace(first..<first, with: new)
                } else if mode == .overwrite, first + new.count <= count {
                    model.replace(first..<first + new.count, with: new)
                }
                editor.type(new, named: "")
            case .digit:
                let digit = new[0] & 15
                if mode != .readOnly, editor.pendingDigit {
                    model.bytes[selection.caret] = model.bytes[selection.caret] & 0xF0 | digit
                } else if mode == .insert {
                    model.remove(selection.ranges)
                    model.replace(first..<first, with: [digit << 4])
                } else if mode == .overwrite, first < count {
                    model.bytes[first] = digit << 4 | model.bytes[first] & 0x0F
                }
                editor.type(hexDigit: digit, named: "")
            case .delete:
                let isForward = Bool.random(using: &random)
                if mode == .insert {
                    if !selection.isCaret {
                        model.remove(selection.ranges)
                    } else if editor.pendingDigit || isForward {
                        model.remove(RangeSet(first..<min(first + 1, count)))
                    } else {
                        model.remove(RangeSet(max(first - 1, 0)..<first))
                    }
                }
                editor.delete(isForward ? .forward : .backward, named: "")
            case .paste:
                if mode == .insert {
                    model.remove(selection.ranges)
                    model.replace(first..<first, with: new)
                } else if mode == .overwrite {
                    let part = new.prefix(count - first)
                    model.replace(first..<first + part.count, with: Array(part))
                }
                editor.replaceSelection(with: ByteRope(new), named: "")
            case .fill:
                if mode != .readOnly {
                    for part in selection.ranges.ranges {
                        for index in part { model.bytes[index] = new[(index - part.lowerBound) % new.count] }
                    }
                }
                editor.fillSelection(with: new, named: "")
            case .replace:
                if mode == .insert || mode == .overwrite && range.count == new.count { model.replace(range, with: new) }
                editor.replace(range, with: ByteRope(new), named: "")
            case .replaceAll:
                // Rarely, as it leaves little to go on with.
                guard number.isMultiple(of: 7) else { continue }
                if mode == .insert || mode == .overwrite && count == new.count { model = Model(new) }
                editor.replaceContents(with: ByteRope(new), named: "")
                keepsNames = false
            case .bookmark: editor.addBookmark(named: "")
            case .mode:
                editor.mode = try #require([.insert, .insert, .overwrite, .readOnly].randomElement(using: &random))
            case .undo:
                guard let last = past.popLast() else { continue }
                editor.restore(last.state, named: "")
                model = last.model
                #expect(editor.bookmarks == last.state.bookmarks && editor.selection == last.state.selection)
                change = nil
                keepsNames = false
            }
            if let change, !change.continuesPrevious { past.append((before, modelBefore)) }

            let isTyping = step == .type || step == .digit
            #expect(change?.continuesPrevious != true || isTyping && wasTyping)
            // A step that did nothing does not come between two keys.
            if change != nil || editor.selection != selection { wasTyping = isTyping }

            let note: Comment = "seed \(seed), step \(number): \(step), \(mode)"
            try #require(try editor.contents.bytes == model.bytes, note)
            checkSelection(editor, note)
            if keepsNames { checkBookmarks(editor, model, before: before, modelBefore, note) }
            for bookmark in editor.bookmarks {
                #expect(bookmark.range.clamped(to: 0..<editor.count) == bookmark.range, note)
            }
        }
    }

    private func checkSelection(_ editor: HexEditor, _ note: Comment) {
        let (selection, everything) = (editor.selection, 0...editor.count)
        #expect(everything.contains(selection.caret) && everything.contains(selection.anchor), note)
        #expect(
            everything.contains(selection.bounds.lowerBound) && everything.contains(selection.bounds.upperBound), note)
    }

    /// A bookmark marks the same bytes after an edit as before, less those that are gone. It may take in new ones that were
    /// inserted between them, but no old one from outside.
    private func checkBookmarks(
        _ editor: HexEditor, _ model: Model, before: HexEditor.State, _ modelBefore: Model, _ note: Comment
    ) {
        let (old, alive) = (Set(modelBefore.names), Set(model.names))
        for bookmark in before.bookmarks {
            let expected = Set(modelBefore.names[bookmark.range]).intersection(alive)
            let now = editor.bookmarks.first { $0.id == bookmark.id }
            let marked = Set(now.map { model.names[$0.range] } ?? []).intersection(old)
            #expect(marked == expected, note)
        }
    }
}
