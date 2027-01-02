import AppKit
import HexFiendCore
import TestSupport
import Testing

@testable import HexFiend

/// Characters that the font does not have are drawn in another way than the rest.
@Suite struct MissingGlyphTests {
    /// The digits do not depend on the encoding. So they have to look the same beside text with such characters, whatever their
    /// colour: each colour is drawn by itself, one after the other.
    @Test(arguments: ByteColors.allCases) func `characters from other fonts leave the digits alone`(colors: ByteColors)
        async throws
    {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "file")
            try Data("▌▛██ Code\n\0\0 日本 é 😀 plain text, and more of it █".utf8).write(to: file)
            let (view, window) = makeView(try ByteRope(contentsOf: file.path))
            try withExtendedLifetime(window) {
                view.style.byteColors = colors
                view.editor.replace(20..<23, with: [0x12, 0x34, 0x56], named: "")
                view.editor.select(40..<40)
                @MainActor func digits(_ encoding: TextEncoding) throws -> Data {
                    view.style.encoding = encoding
                    let layout = view.hexLayout
                    let start = layout.x(of: 0, in: .hex)
                    let area = NSRect(x: 0, y: 0, width: layout.x(of: 0, in: .text) - 10, height: view.bounds.height)
                    #expect(start < area.width)
                    let image = try #require(view.bitmapImageRepForCachingDisplay(in: area))
                    view.cacheDisplay(in: area, to: image)
                    return try #require(image.tiffRepresentation)
                }
                let (ascii, utf8) = try (digits(.ascii), digits(.utf8))
                #expect(ascii == utf8)
            }
        }
    }
}
