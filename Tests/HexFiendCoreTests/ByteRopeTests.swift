import Foundation
import HexFiendCore
import TestSupport
import Testing

struct ByteRopeTests {
    @Test func `an empty rope has nothing to read`() throws {
        let rope = ByteRope()
        #expect(rope.isEmpty)
        #expect(try rope.read(0..<0) == [])
    }

    @Test(arguments: [1, 2, 3])
    func `random edits agree with an array`(seed: UInt64) throws {
        var generator = SeededGenerator(seed: seed)
        var array = generator.bytes(5000)
        var rope = ByteRope(array)
        for _ in 0..<2000 {
            let start = Int.random(in: 0...array.count, using: &generator)
            let end = Int.random(in: start...min(array.count, start + 40), using: &generator)
            let new = generator.bytes(Int.random(in: 0...40, using: &generator))
            array.replaceSubrange(start..<end, with: new)
            rope.replaceSubrange(start..<end, with: ByteRope(new))
            #expect(rope.count == array.count)
        }
        #expect(try rope.bytes == array)
        for _ in 0..<200 {
            let start = Int.random(in: 0...array.count, using: &generator)
            let end = Int.random(in: start...array.count, using: &generator)
            #expect(try rope.read(start..<end) == Array(array[start..<end]))
            #expect(try rope[start..<end].bytes == Array(array[start..<end]))
        }
    }

    @Test func `editing a copy leaves the original alone`() throws {
        let original = ByteRope("Hello, world".utf8)
        var copy = original
        copy.replaceSubrange(0..<5, with: ByteRope("Goodbye".utf8))
        #expect(try original.bytes == Array("Hello, world".utf8))
        #expect(try copy.bytes == Array("Goodbye, world".utf8))
    }

    @Test func `typing makes one piece, not one per keystroke`() {
        var rope = ByteRope(repeating: 0, count: 1 << 40)
        for offset in 0..<1000 { rope.replaceSubrange(offset + 9..<offset + 9, with: [65]) }
        #expect(rope.count == 1 << 40 + 1000)
        #expect(rope.pieces().count == 3)
    }

    @Test func `removing an insertion rejoins the file around it`() async throws {
        try await withTemporaryFolder { folder in
            let path = folder.appending(path: "file").path
            try Data(count: 100).write(to: URL(filePath: path))
            var rope = try ByteRope(contentsOf: path)
            rope.replaceSubrange(50..<50, with: [1, 2, 3])
            #expect(rope.pieces().count == 3)
            #expect(rope.editedRanges(in: 0..<rope.count) == RangeSet(50..<53))
            #expect(!rope.isNew && rope[50..<53].isNew)
            #expect(ByteRope().isNew && ByteRope(repeating: 1, count: 9).isNew)
            rope.replaceSubrange(50..<53, with: [])
            #expect(rope.pieces().count == 1)
        }
    }
}

struct FileTests {
    @Test func `a missing file is reported in words`() {
        let error = #expect(throws: ByteError.self) { try ByteRope(contentsOf: "/no/such/file") }
        #expect(error?.description == "Could not open “/no/such/file”: No such file or directory")
    }

    @Test func `a folder is not a file`() {
        #expect(throws: ByteError.self) { try ByteRope(contentsOf: "/") }
    }

    @Test(.timeLimit(.minutes(5))) func `a named pipe is refused without waiting for a writer`() async throws {
        try await withTemporaryFolder { folder in
            let path = folder.appending(path: "pipe").path
            try #require(mkfifo(path, 0o600) == 0)
            let error = #expect(throws: ByteError.self) { try ByteRope(contentsOf: path) }
            #expect(error?.reason == .notAFile)
        }
    }

    @Test func `a read-only file can be saved as another`() async throws {
        try await withTemporaryFolder { folder in
            let original = folder.appending(path: "original")
            try Data("read only".utf8).write(to: original)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: original.path)
            var rope = try ByteRope(contentsOf: original.path)
            rope.replaceSubrange(0..<4, with: ByteRope("READ".utf8))
            let copy = folder.appending(path: "copy")
            try rope.write(to: copy.path, replacing: original.path)
            #expect(try Data(contentsOf: copy) == Data("READ only".utf8))
        }
    }

    @Test func `a file that shrinks is an error, not a crash`() async throws {
        try await withTemporaryFolder { folder in
            let url = folder.appending(path: "file")
            try Data(count: 1 << 20).write(to: url)
            let rope = try ByteRope(contentsOf: url.path)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: 10)
            #expect(throws: ByteError.self) { try rope.read(0..<100) }
        }
    }

    @Test(arguments: [true, false])
    func `saving writes the edited bytes`(replacing: Bool) async throws {
        try await withTemporaryFolder { folder in
            var generator = SeededGenerator(seed: 7)
            var array = generator.bytes(3 << 20)
            let original = folder.appending(path: "original")
            try Data(array).write(to: original)
            var rope = try ByteRope(contentsOf: original.path)
            // An overwrite, which leaves the rest in place, and an insertion, which moves everything after it.
            array.replaceSubrange(10..<14, with: [1, 2, 3, 4])
            rope.replaceSubrange(10..<14, with: [1, 2, 3, 4])
            array.replaceSubrange(2_000_000..<2_000_001, with: [9, 9, 9])
            rope.replaceSubrange(2_000_000..<2_000_001, with: [9, 9, 9])

            let copy = folder.appending(path: "copy")
            try rope.write(to: copy.path, replacing: replacing ? original.path : nil)
            #expect(try Data(contentsOf: copy) == Data(array))
            #expect(throws: ByteError.self) { try rope.write(to: copy.path) }
        }
    }

    @Test func `a clone is not trusted when the original changed behind our back`() async throws {
        try await withTemporaryFolder { folder in
            let original = folder.appending(path: "original")
            try Data(repeating: 1, count: 1000).write(to: original)
            let rope = try ByteRope(contentsOf: original.path)
            let expected = try rope.bytes
            try FileManager.default.removeItem(at: original)
            try Data(repeating: 2, count: 1000).write(to: original)
            let copy = folder.appending(path: "copy")
            try rope.write(to: copy.path, replacing: original.path)
            #expect(try Array(Data(contentsOf: copy)) == expected)
        }
    }

    @Test func `saving in place survives bytes that swap places`() async throws {
        try await withTemporaryFolder { folder in
            let url = folder.appending(path: "disk")
            let bytes = Array(UInt8.min...UInt8.max)
            try Data(bytes).write(to: url)
            let rope = try ByteRope(contentsOf: url.path)
            var swapped = rope[128..<256]
            swapped.append(rope[0..<128])
            try swapped.writeInPlace(to: url.path)
            #expect(try Array(Data(contentsOf: url)) == Array(bytes[128...] + bytes[..<128]))
            #expect(throws: ByteError.self) { try rope[0..<5].writeInPlace(to: url.path) }
        }
    }
}

@Suite struct InflateTests {
    // All made with Python's zlib module.
    @Test(arguments: [
        ("7801010500FAFF68656C6C6F062C0215", Inflate.Wrapper.zlib),  // stored
        ("789CCB48CDC9C90700062C0215", .zlib),  // fixed codes
        ("CB48CDC9C90700", .none),
        ("1F8B08000000000002FFCB48CDC9C9070086A6103605000000", .gzip),
    ]) func `decompresses`(hex: String, wrapper: Inflate.Wrapper) throws {
        let bytes = try #require(HexText.bytes(hex))
        #expect(Inflate.decompress(bytes, wrapper: wrapper) == Array("hello".utf8))
        #expect(Inflate.decompress(Array(bytes.dropLast(bytes.count - 3)), wrapper: wrapper) == nil)
    }

    @Test func `decompresses codes made for the text`() throws {
        let hex = """
            78da8d94c10a80300c437fc55fdb50f4a0e0c1ffc7c39085bea67819737669daa4ebdbd39676de475bf6765ddf7eddce275bfb0c1f\
            070cd79301d9f31c5c258762c9814408b604b008c1d09f630f3c3d663d159332b39223ac61341741029c5e238778c7a8a3353940b2\
            4f59fe915823a18ce9e9cc837b644c0159837100b8a162f4b7b2a9991b3633fad975534b8619e42648e5dcd1623384356dbaa590cb\
            6437aad043c17630825b8db2bd7a02f3592a679d32b92a296b3d30f93390eb1a8dc4092f957374dc2b4963b847c33837da3fff46af\
            5e36db6768
            """
        let bytes = try #require(HexText.bytes(hex))
        let text = try #require(Inflate.decompress(bytes))
        let words = String(decoding: text, as: UTF8.self).split(separator: " ")
        #expect(words.count == 300)
        #expect(Set(words) == ["alpha", "beta", "gamma", "delta"])
    }

    @Test func `a disk that lies about its size is refused`() {
        #expect(FileSource.size(ofDiskWith: 4, blocksOf: 512) == 2048)
        #expect(FileSource.size(ofDiskWith: 0, blocksOf: 0) == 0)
        #expect(FileSource.size(ofDiskWith: 1 << 54, blocksOf: 512) == nil)
        #expect(FileSource.size(ofDiskWith: .max, blocksOf: .max) == nil)
    }
}
