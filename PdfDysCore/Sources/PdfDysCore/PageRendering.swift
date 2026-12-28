import AppKit
import PDFKit

extension PDFPage {
    /// Taille de la page telle qu'elle est affichée, rotation comprise.
    public var displaySize: CGSize {
        let box = bounds(for: .cropBox)
        return rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }
}

public enum PageRendering {
    /// Dessine la fiche puis les textes. Origine du contexte en bas à gauche.
    public static func draw(page: PDFPage, items: [TextItem], marks: [MarkItem] = [], maths: [MathItem] = [], in context: CGContext) {
        let size = page.displaySize
        context.saveGState()
        page.draw(with: .cropBox, to: context)
        context.restoreGState()

        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        // Même ordre qu'à l'écran : surligneur, tracés, puis textes.
        for mark in marks where mark.kind == .highlight { mark.draw(in: context) }
        for mark in marks where mark.kind != .highlight { mark.draw(in: context) }
        for math in maths where !math.isBlank { MathLayout(math).draw(in: context, at: math.frame.origin, ink: math.ink) }
        for item in items where !item.isBlank {
            let layout = TextLayout(item: item, pageWidth: size.width)
            layout.draw(at: CGPoint(x: item.x, y: item.baseline - layout.firstBaseline))
        }
        NSGraphicsContext.current = previous
        context.restoreGState()
    }

    /// PDF aplati, texte et tracés conservés en vectoriel.
    public static func flattenedPDF(document: PDFDocument, items: [TextItem], marks: [MarkItem] = [],
                                    maths: [MathItem] = []) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { return nil }
            var box = CGRect(origin: .zero, size: page.displaySize)
            context.beginPage(mediaBox: &box)
            draw(page: page, items: items.filter { $0.page == index },
                 marks: marks.filter { $0.page == index }, maths: maths.filter { $0.page == index }, in: context)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }

    public static func image(page: PDFPage, items: [TextItem], marks: [MarkItem] = [], maths: [MathItem] = [], width: CGFloat) -> CGImage? {
        let size = page.displaySize
        let scale = width / size.width
        guard let context = CGContext(
            data: nil, width: Int(width), height: max(1, Int(size.height * scale)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        draw(page: page, items: items, marks: marks, maths: maths, in: context)
        return context.makeImage()
    }
}
