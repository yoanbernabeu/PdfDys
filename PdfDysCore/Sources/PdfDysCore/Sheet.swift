import CoreGraphics
import Foundation

/// Feuilles vierges au format A4.
public enum SheetKind: String, Codable, CaseIterable, Sendable {
    case seyes, grid, blank

    public var label: String {
        switch self {
        case .seyes: "Grands carreaux"
        case .grid: "Petits carreaux"
        case .blank: "Page blanche"
        }
    }

    public func pdf() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let consumer = CGDataConsumer(data: data), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        c.beginPDFPage(nil)
        draw(in: c, size: box.size)
        c.endPDFPage()
        c.closePDF()
        return data as Data
    }

    private func draw(in c: CGContext, size: CGSize) {
        let mm: CGFloat = 72 / 25.4
        func lines(from start: CGFloat, step: CGFloat, to end: CGFloat, horizontal: Bool, width: CGFloat, _ color: CGColor) {
            c.setStrokeColor(color)
            c.setLineWidth(width)
            for v in stride(from: start, to: end, by: step) {
                c.strokeLineSegments(between: horizontal
                    ? [CGPoint(x: 0, y: size.height - v), CGPoint(x: size.width, y: size.height - v)]
                    : [CGPoint(x: v, y: 0), CGPoint(x: v, y: size.height)])
            }
        }
        // Les lignes d'écriture sont assez foncées pour l'alignement au clic ; les interlignes, trop pâles pour l'attirer.
        let writing = CGColor(red: 0.50, green: 0.52, blue: 0.78, alpha: 1), pale = CGColor(red: 0.84, green: 0.89, blue: 0.97, alpha: 1)
        switch self {
        case .blank: break
        case .grid:
            lines(from: 5 * mm, step: 5 * mm, to: size.width, horizontal: false, width: 0.4, CGColor(red: 0.66, green: 0.76, blue: 0.92, alpha: 1))
            lines(from: 5 * mm, step: 5 * mm, to: size.height, horizontal: true, width: 0.6, CGColor(red: 0.50, green: 0.60, blue: 0.82, alpha: 1))
        case .seyes:
            lines(from: 26 * mm, step: 2 * mm, to: size.height - 12 * mm, horizontal: true, width: 0.35, pale)
            lines(from: 41 * mm, step: 8 * mm, to: size.width, horizontal: false, width: 0.5, CGColor(red: 0.76, green: 0.77, blue: 0.93, alpha: 1))
            lines(from: 32 * mm, step: 8 * mm, to: size.height - 12 * mm, horizontal: true, width: 0.7, writing)
            lines(from: 33 * mm, step: size.width, to: size.width, horizontal: false, width: 0.9, CGColor(red: 0.90, green: 0.36, blue: 0.46, alpha: 1))
        }
    }
}
