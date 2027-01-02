import HexFiendCore
import HexFiendModels
import TestSupport
import Testing

@Suite struct ComparisonModelTests {
    private func model(_ left: ByteRope, _ right: ByteRope) -> ComparisonModel {
        ComparisonModel(.init(name: "left", contents: left), .init(name: "right", contents: right, start: 512))
    }

    /// Something added, something changed, something removed.
    private var changed: ComparisonModel {
        model(ByteRope("0123456789abcdefghij".utf8), ByteRope("01xx23456789ABCdefgh".utf8))
    }

    @Test func `keeps left and right apart`() async {
        let model = changed
        #expect(model.comparison == nil && model.differences(on: .left).isEmpty)
        #expect(model.counterpart(of: 7, on: .left) == 7)
        await model.finish()
        #expect(model.differences(on: .left) == [10..<13, 18..<20])
        #expect(model.differences(on: .right) == [2..<4, 12..<15])
        #expect(model.counterpart(of: 5, on: .left) == 7 && model.counterpart(of: 7, on: .right) == 5)
        #expect(model.content(.left).name == "left" && model.content(.right).start == 512)
        #expect(model.editor(.left).count == 20 && !model.editor(.right).isEditable)
        #expect(model.editor(.left) !== model.editor(.right))
    }

    @Test func `says what is different about the bytes`() async {
        let model = changed
        #expect(model.marks(on: .left) == model.marks(on: .right) && model.marks(on: .left).changed.isEmpty)
        await model.finish()
        let (left, right) = (model.marks(on: .left), model.marks(on: .right))
        #expect(left.changed == [10..<13] && left.added == [18..<20] && left.missing == [2..<2])
        #expect(right.changed == [12..<15] && right.added == [2..<4] && right.missing == [20..<20])
    }

    @Test func `sorts a change that also made something longer`() async {
        let model = model([1, 2, 3, 4], [1, 7, 8, 9, 4])
        await model.finish()
        let (left, right) = (model.marks(on: .left), model.marks(on: .right))
        #expect(left.changed == [1..<3] && left.added.isEmpty && left.missing == [3..<3])
        #expect(right.changed == [1..<3] && right.added == [3..<4] && right.missing.isEmpty)
        // At the same offsets nothing lines up again, and what is longer goes on at the end.
        model.alignment = .fixed
        #expect(model.marks(on: .right).changed.isEmpty)
        await model.finish()
        #expect(model.marks(on: .left).changed == [1..<4] && model.marks(on: .left).missing == [4..<4])
        #expect(model.marks(on: .right).changed == [1..<4] && model.marks(on: .right).added == [4..<5])
    }

    @Test(arguments: 1...20) func `together the marks are the differences`(seed: UInt64) async throws {
        var generator = SeededGenerator(seed: seed)
        func bytes() -> ByteRope { ByteRope((0..<60).map { _ in UInt8.random(in: 0..<4, using: &generator) }) }
        let model = model(bytes(), bytes())
        await model.finish()
        let differences = try #require(model.comparison?.differences)
        for side in ByteComparison.Side.allCases {
            let marks = model.marks(on: side)
            #expect(RangeSet(marks.changed).isDisjoint(RangeSet(marks.added)))
            #expect(RangeSet(marks.changed + marks.added) == RangeSet(model.differences(on: side)))
            #expect(marks.missing.count == model.marks(on: side.opposite).added.count)
        }
        #expect(model.marks(on: .left).changed.map(\.count) == model.marks(on: .right).changed.map(\.count))
        #expect(differences.allSatisfy { !$0.left.isEmpty || !$0.right.isEmpty })
    }

    @Test(arguments: [HexEditor.Direction.forward, .backward]) func `goes round and selects on both sides`(
        direction: HexEditor.Direction
    ) async throws {
        let model = changed
        #expect(model.step(direction) == nil)
        await model.finish()
        let all = try #require(model.comparison?.differences)
        #expect(all.count == 3)
        let order = direction == .forward ? [0, 1, 2, 0] : [2, 1, 0, 2]
        for index in order {
            #expect(model.step(direction) == all[index])
            #expect(model.current == index)
            #expect(model.editor(.left).selection.bounds == all[index].left)
            #expect(model.editor(.right).selection.bounds == all[index].right)
        }
        let back: HexEditor.Direction = direction == .forward ? .backward : .forward
        #expect(model.step(back) == all[order[2]])
    }

    @Test func `starts over when the alignment changes`() async {
        let model = changed
        await model.finish()
        _ = model.step(.forward)
        model.alignment = .shifting
        #expect(model.current == 0 && model.comparison != nil)
        model.alignment = .fixed
        #expect(model.current == nil && model.comparison == nil)
        await model.finish()
        #expect(model.counterpart(of: 7, on: .left) == 7)
        #expect(model.differences(on: .left).first == 2..<20)
    }

    @Test func `equal bytes have no differences to go to`() async {
        let model = model([1, 2, 3], [1, 2, 3])
        await model.finish()
        #expect(model.comparison?.differences.isEmpty == true)
        #expect(model.step(.forward) == nil && model.step(.backward) == nil && model.current == nil)
    }

    @Test func `a disk that fails is a problem and not a result`() async {
        let model = model(ByteRope(BrokenDisk()), ByteRope(repeating: 0, count: 100))
        await model.finish()
        #expect(model.problem == BrokenDisk.error && model.comparison == nil)
    }

    @Test func `a comparison that was stopped changes nothing and lets go of its files`() async throws {
        let isReleased = try await isReleased {
            let disk = InterruptedDisk()
            let model = model(ByteRope(disk), ByteRope(repeating: 0, count: 100))
            var isStopped = false
            disk.interrupt {
                model.stop()
                isStopped = true
            }
            await model.finish()
            #expect(isStopped && model.comparison == nil && model.problem == nil)
            return disk
        }
        #expect(isReleased)
    }
}
