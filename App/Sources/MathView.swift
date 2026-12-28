import AppKit
import PdfDysCore

/// Fraction, opération posée ou tableau : on clique dans une case et on tape.
final class MathView: NSView {
    private static let pad: CGFloat = 8

    private(set) var item: MathItem
    private weak var canvas: CanvasView?
    private var selected = false
    private var editor: MathEditor?

    init(item: MathItem, canvas: CanvasView) {
        self.item = item
        self.canvas = canvas
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { editor != nil }

    /// Repère et droite graduée se comportent comme du papier : on écrit et on trace dessus.
    override func hitTest(_ point: NSPoint) -> NSView? {
        canvas?.model.tool == .write && item.isEditable ? super.hitTest(point) : nil
    }

    func show(_ item: MathItem, selected: Bool, editing: Bool) {
        self.item = item
        self.selected = selected
        frame = item.frame.insetBy(dx: -Self.pad, dy: -Self.pad)
        if !editing {
            editor = nil
        } else if editor == nil {
            editor = MathEditor(item)
            window?.makeFirstResponder(self)
        } else if editor?.item != item {
            editor?.replace(item)
        }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if selected {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
            Ink.blue.color.withAlphaComponent(0.05).setFill()
            path.fill()
            Ink.blue.color.withAlphaComponent(editor == nil ? 0.8 : 0.35).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        let layout = MathLayout(item)
        let origin = CGPoint(x: Self.pad, y: Self.pad)
        if let editor, let cell = layout.cells.first(where: { $0.id == editor.cell }) {
            Ink.blue.color.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: cell.rect.offsetBy(dx: origin.x, dy: origin.y), xRadius: 2, yRadius: 2).fill()
            item.ink.color.setFill()
            let x = cell.carets[min(editor.caret, cell.carets.count - 1)] + origin.x
            CGRect(x: x - 0.5, y: cell.rect.minY + origin.y + 1, width: 1.2, height: cell.rect.height - 2).fill()
        }
        layout.draw(in: context, at: origin, ink: item.ink, showsCells: selected)
    }

    override func resetCursorRects() {
        guard canvas?.model.tool == .write, item.isEditable else { return }
        addCursorRect(bounds, cursor: .openHand)
        for cell in MathLayout(item).cells {
            addCursorRect(cell.rect.offsetBy(dx: Self.pad, dy: Self.pad), cursor: .iBeam)
        }
    }

    // MARK: Souris

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let canvas, !canvas.drag(item.id, from: event) else { return }
        let p = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: p.x - Self.pad, y: p.y - Self.pad)
        guard MathEditor.cell(at: point, in: item) != nil else { canvas.model.select(item.id); return }
        canvas.model.editMath(item.id)
        _ = editor?.click(point)
        needsDisplay = true
    }

    // MARK: Clavier

    private func edit(_ body: (inout MathEditor) -> Void) {
        guard var next = editor else { return }
        body(&next)
        editor = next
        if next.item != item { canvas?.model.commitMath(next.item) }
        needsDisplay = true
    }

    func insert(_ text: String) { edit { $0.insert(text) } }
    func insertPart(_ kind: MathPart.Kind) { edit { $0.insertPart(kind) } }

    override func keyDown(with event: NSEvent) {
        if editor == nil { super.keyDown(with: event) } else { interpretKeyEvents([event]) }
    }

    override func insertText(_ insertString: Any) {
        if let text = insertString as? String { insert(text) }
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertTab(_:)): edit { $0.next() }
        case #selector(insertBacktab(_:)): edit { $0.next(-1) }
        case #selector(insertNewline(_:)):
            // Entrée : case suivante, puis fin. Une fraction se termine tout de suite.
            var isDone = item.kind == .expression
            if !isDone { edit { isDone = !$0.next() } }
            if isDone { canvas?.model.endEditing() }
        case #selector(deleteBackward(_:)): edit { $0.deleteBackward() }
        case #selector(moveLeft(_:)): edit { $0.move(dx: -1, dy: 0) }
        case #selector(moveRight(_:)): edit { $0.move(dx: 1, dy: 0) }
        case #selector(moveUp(_:)): edit { $0.move(dx: 0, dy: -1) }
        case #selector(moveDown(_:)): edit { $0.move(dx: 0, dy: 1) }
        case #selector(cancelOperation(_:)): canvas?.model.endEditing()
        default: break
        }
    }
}
