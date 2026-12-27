import HexFiend
import QuickLookUI

/// Shows the bytes of a file when you press the space bar in Finder.
///
/// Quick Look asks for a view, not for a picture, and gives this process little memory. The hex view needs little, whatever
/// the size of the file. `Info.plist` lists the kinds of files; the manual says which ones Finder leaves to others.
final class PreviewController: NSViewController, QLPreviewingController {
    private let bytes = HexView(editor: HexEditor(mode: .readOnly))

    override func loadView() {
        bytes.style.byteColors = .kind
        view = bytes
    }

    func preparePreviewOfFile(at url: URL) async throws {
        bytes.editor.reset(to: try ByteRope(contentsOf: url.path))
    }
}
