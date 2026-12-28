import AppKit
import SwiftUI

/// Haut de la fenêtre : glisser la déplace, double-cliquer l'agrandit à tout l'écran (sans le mode plein écran) ou la remet comme avant.
struct TitleBarArea: NSViewRepresentable {
    func makeNSView(context: Context) -> TitleBarView { TitleBarView() }
    func updateNSView(_ view: TitleBarView, context: Context) {}
}

final class TitleBarView: NSView {
    override var mouseDownCanMoveWindow: Bool { false } // sinon le double-clic n'arrive pas ici
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
    }
}
