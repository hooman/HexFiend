internal import AppKit
internal import HexFiendCore

/// Bytes on the clipboard.
///
/// Copying ten gigabytes should not read ten gigabytes. Within this process the clipboard therefore holds the rope
/// itself, and other apps get the bytes when they ask for them.
///
/// Those have a limit: beyond ``limit`` they are offered nothing, since the bytes would have to fit into their memory and
/// ours. Hex views in this process always get everything.
enum HexPasteboard {
    /// Marks our own contents. The data under it is empty; the bytes are in ``latest``.
    private static let ropeType = NSPasteboard.PasteboardType("io.github.hooman.hexfiend.bytes")
    private static let dataType = NSPasteboard.PasteboardType("public.data")

    /// What was copied last, and the state of the clipboard right after.
    private static var latest: (bytes: ByteRope, changeCount: Int)?

    /// The most bytes to hand to other apps.
    private static let limit = 512 << 20

    /// Copies bytes.
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - pasteboard: Where to put them.
    ///   - text: Makes the text for apps that want text.
    static func write(_ bytes: ByteRope, to pasteboard: NSPasteboard, text: @escaping @MainActor ([UInt8]) -> String) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(Data(), forType: ropeType)
        let provider = Provider(bytes: bytes, text: text)
        if bytes.count <= limit { item.setDataProvider(provider, forTypes: [dataType]) }
        // Text takes three characters for a byte.
        if bytes.count <= limit / 8 { item.setDataProvider(provider, forTypes: [.string, dataType]) }
        pasteboard.writeObjects([item])
        latest = (bytes, pasteboard.changeCount)
    }

    /// The bytes on the clipboard, or `nil` if there is only text or something else.
    static func bytes(from pasteboard: NSPasteboard) -> ByteRope? {
        if pasteboard.types?.contains(ropeType) == true, let latest, latest.changeCount == pasteboard.changeCount {
            return latest.bytes
        }
        // From another process that runs this view.
        guard pasteboard.types?.contains(ropeType) == true else { return nil }
        return pasteboard.data(forType: dataType).map { ByteRope($0) }
    }

    private final class Provider: NSObject, NSPasteboardItemDataProvider {
        private let bytes: ByteRope
        private let text: @MainActor ([UInt8]) -> String

        init(bytes: ByteRope, text: @escaping @MainActor ([UInt8]) -> String) {
            self.bytes = bytes
            self.text = text
        }

        nonisolated func pasteboard(
            _ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
        ) {
            // There is no way to report an error here. The other app finds the type without data and does not paste.
            guard let bytes = try? bytes.read(0..<bytes.count) else { return }
            if type == .string {
                // AppKit asks on the main thread, where the clipboard was written.
                item.setString(MainActor.assumeIsolated { text(bytes) }, forType: .string)
            } else {
                item.setData(Data(bytes), forType: type)
            }
        }
    }
}
