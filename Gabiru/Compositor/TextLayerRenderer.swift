import AppKit
import CoreImage

enum TextLayerRenderer {
    private static let maxLineWidth: CGFloat = 1600
    private static let padding: CGFloat = 24
    private static let renderScale: CGFloat = 2

    static func makeImage(text: String, fontSize: Double, color: RGBAColor, bold: Bool) -> CIImage? {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 0, height: -2)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: CGFloat(max(8, fontSize)), weight: bold ? .bold : .regular),
            .foregroundColor: NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha),
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]
        let attributed = NSAttributedString(string: content, attributes: attributes)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let measured = attributed.boundingRect(
            with: CGSize(width: maxLineWidth, height: .greatestFiniteMagnitude),
            options: options
        )
        let drawWidth = ceil(measured.width) + 2
        let drawHeight = ceil(measured.height) + 2
        guard drawWidth.isFinite, drawHeight.isFinite, drawWidth > 0, drawHeight > 0 else { return nil }

        let logicalWidth = drawWidth + padding * 2
        let logicalHeight = drawHeight + padding * 2
        let pixelWidth = Int((logicalWidth * renderScale).rounded(.up))
        let pixelHeight = Int((logicalHeight * renderScale).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth <= 8192, pixelHeight <= 8192 else { return nil }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.scaleBy(x: renderScale, y: renderScale)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        attributed.draw(
            with: CGRect(x: padding, y: padding, width: drawWidth, height: drawHeight),
            options: options
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else { return nil }
        return CIImage(cgImage: cgImage)
    }
}
