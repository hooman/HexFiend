import HexFiend
import QuickLookUI

/// Shows the bytes of a file when you press the space bar in Finder.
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
