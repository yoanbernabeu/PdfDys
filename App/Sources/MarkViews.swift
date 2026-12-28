import AppKit
import PDFKit
import PdfDysCore

/// Calque transparent aux clics : c'est la page qui reçoit tous les gestes.
final class LayerView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class MarkView: NSView {
    private(set) var mark: MarkItem
    private let page: PDFPage

    init(mark: MarkItem, page: PDFPage) {
        self.mark = mark
        self.page = page
        super.init(frame: mark.frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func show(_ mark: MarkItem) {
        guard mark != self.mark || frame != mark.frame else { return }
        self.mark = mark
        frame = mark.frame
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.translateBy(x: -frame.minX, y: -frame.minY)
        if mark.kind == .highlight {
            // On redessine la fiche dessous pour que l'encre du surligneur s'y mélange.
            context.saveGState()
            context.clip(to: mark.frame)
            context.setFillColor(.white)
            context.fill(mark.frame)
            context.translateBy(x: 0, y: page.displaySize.height)
            context.scaleBy(x: 1, y: -1)
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
        }
        mark.draw(in: context)
    }
}

/// Extrémité d'un tracé, à reprendre pour l'allonger ou le réorienter.
final class HandleView: NSView {
    static let side: CGFloat = 32
    weak var canvas: CanvasView?
    let index: Int

    init(index: Int) {
        self.index = index
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        isHidden = true
        setAccessibilityLabel("Extrémité du tracé")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 9, dy: 9))
        NSColor.white.setFill()
        path.fill()
        Ink.blue.color.setStroke()
        path.lineWidth = 2.5
        path.stroke()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { canvas?.dragHandle(index, from: event) }
}
