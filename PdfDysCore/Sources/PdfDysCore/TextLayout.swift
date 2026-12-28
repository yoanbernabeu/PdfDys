import AppKit

/// Mise en page d'un texte, partagée par l'écran et l'export pour garantir un rendu identique.
public final class TextLayout {
    public static let pageMargin: CGFloat = 8

    public static func font(size: CGFloat) -> NSFont {
        // Verdana : lettres larges et bien distinctes, présente sur tous les Mac.
        NSFont(name: "Verdana", size: size) ?? .systemFont(ofSize: size)
    }

    public static func attributes(size: CGFloat, ink: Ink) -> [NSAttributedString.Key: Any] {
        [.font: font(size: size), .foregroundColor: ink.color]
    }

    /// Largeur disponible avant le bord droit de la page.
    public static func maxWidth(x: CGFloat, pageWidth: CGFloat) -> CGFloat {
        max(24, pageWidth - x - pageMargin)
    }

    private let storage: NSTextStorage
    private let manager = NSLayoutManager()
    private let container: NSTextContainer

    public let size: CGSize
    /// Distance entre le haut du cadre et la première ligne de base.
    public let firstBaseline: CGFloat
    /// Lignes de base relatives au haut du cadre.
    public let baselines: [CGFloat]

    public init(item: TextItem, pageWidth: CGFloat) {
        // Un texte vide garde la hauteur d'une ligne, pour afficher le curseur.
        let string = item.text.isEmpty ? " " : item.text
        storage = NSTextStorage(string: string,
                                attributes: Self.attributes(size: item.size, ink: item.ink))
        container = NSTextContainer(size: CGSize(
            width: Self.maxWidth(x: item.x, pageWidth: pageWidth),
            height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)

        var found: [CGFloat] = []
        let lm = manager
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: container)) { rect, _, _, range, _ in
            found.append(rect.minY + lm.location(forGlyphAt: range.location).y)
        }
        var used = lm.usedRect(for: container).size
        used.height = max(used.height, lm.extraLineFragmentRect.maxY)
        size = CGSize(width: ceil(used.width), height: ceil(used.height))
        baselines = found
        firstBaseline = found.first ?? item.size
    }

    /// Dessine dans le contexte courant, qui doit être orienté vers le bas.
    public func draw(at origin: CGPoint) {
        manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: origin)
    }
}

extension TextItem {
    public func frame(pageWidth: CGFloat) -> CGRect {
        let layout = TextLayout(item: self, pageWidth: pageWidth)
        return CGRect(x: x, y: baseline - layout.firstBaseline,
                      width: layout.size.width, height: layout.size.height)
    }
}
