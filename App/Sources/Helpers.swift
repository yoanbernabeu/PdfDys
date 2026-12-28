import AppKit
import ImageIO
import PdfDysCore

enum Pictures {
    /// Réduit l'image pour que la fiche reste légère.
    static func prepare(_ data: Data) -> (data: Data, size: CGSize)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1400,
              ] as CFDictionary) else { return nil }
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let rep = NSBitmapImageRep(cgImage: image)
        guard let result = rep.representation(using: hasAlpha ? .png : .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
        return (result, CGSize(width: image.width, height: image.height))
    }
}
