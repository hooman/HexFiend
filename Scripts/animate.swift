// Joins pictures of a window into an animated GIF, with a line below each that says which keys were pressed and why.
//
// Usage: animate <list of frames> <output.gif>
//
// Each line of the list has four parts with tabs between them: the picture, how many seconds to show it, the keys (or nothing)
// and the text. All pictures must have the same size. Part of Scripts/screenshots.sh.
import AppKit
import ImageIO
import UniformTypeIdentifiers

struct Frame {
    let image: CGImage
    /// Pixels per point: 2 on a sharp screen. `screencapture` stores it as the resolution.
    let scale: CGFloat
    let seconds: Double
    let keys: String
    let text: String

    init(_ line: Substring) throws {
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, let seconds = Double(parts[1]),
            let bitmap = NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: parts[0]))),
            let image = bitmap.cgImage
        else { throw CocoaError(.fileReadCorruptFile) }
        self.image = image
        scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        (self.seconds, keys, text) = (seconds, parts[2], parts[3])
    }

    /// The window on a plain background. A GIF has no half-transparent pixels, so the round corners need one.
    func drawn() -> CGImage? {
        let margin: CGFloat = 16
        let strip: CGFloat = 48
        let window = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let size = CGSize(width: window.width + 2 * margin, height: window.height + margin + strip)
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor(white: 0.9, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        context.draw(image, in: CGRect(origin: CGPoint(x: margin, y: strip), size: window))

        let label = NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(white: 0.15, alpha: 1)])
        let cap = NSAttributedString(
            string: keys,
            attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.black])
        let key = keys.isEmpty ? CGSize.zero : CGSize(width: max(cap.size().width + 16, 28), height: 26)
        let gap: CGFloat = keys.isEmpty ? 0 : 10
        var x = (size.width - key.width - gap - label.size().width) / 2
        if !keys.isEmpty {
            let rect = CGRect(x: x, y: (strip - key.height) / 2, width: key.width, height: key.height)
            let shape = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            NSColor.white.setFill()
            shape.fill()
            NSColor(white: 0.6, alpha: 1).setStroke()
            shape.stroke()
            cap.draw(at: CGPoint(x: rect.midX - cap.size().width / 2, y: rect.midY - cap.size().height / 2))
            x = rect.maxX + gap
        }
        label.draw(at: CGPoint(x: x, y: (strip - label.size().height) / 2))
        return context.makeImage()
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("Usage: animate <list of frames> <output.gif>") }
let frames = try String(contentsOfFile: arguments[1], encoding: .utf8).split(separator: "\n").map(Frame.init)
guard Set(frames.map { [$0.image.width, $0.image.height] }).count == 1 else {
    fatalError("The pictures differ in size.")
}
guard
    let gif = CGImageDestinationCreateWithURL(
        URL(filePath: arguments[2]) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
else { fatalError("Cannot write \(arguments[2]).") }
// 0 means: again and again.
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for frame in frames {
    guard let image = frame.drawn() else { fatalError("Cannot draw a picture.") }
    let time = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.seconds]] as CFDictionary
    CGImageDestinationAddImage(gif, image, time)
}
guard CGImageDestinationFinalize(gif) else { fatalError("Cannot write \(arguments[2]).") }
print("\(arguments[2]): \(frames.count) frames, \(frames.map(\.seconds).reduce(0, +)) seconds")
