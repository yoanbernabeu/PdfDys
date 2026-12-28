import AppKit

/// Les quatre encres du stylo.
public enum Ink: String, Codable, CaseIterable, Sendable {
    case blue, black, red, green

    public var color: NSColor {
        switch self {
        case .blue: NSColor(srgbRed: 0.11, green: 0.25, blue: 0.75, alpha: 1)
        case .black: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1)
        case .red: NSColor(srgbRed: 0.80, green: 0.11, blue: 0.20, alpha: 1)
        case .green: NSColor(srgbRed: 0.04, green: 0.46, blue: 0.27, alpha: 1)
        }
    }

    public var label: String {
        switch self {
        case .blue: "Bleu"
        case .black: "Noir"
        case .red: "Rouge"
        case .green: "Vert"
        }
    }
}

/// Un texte écrit par l'élève.
///
/// Coordonnées en points, origine en haut à gauche de la page telle qu'elle est affichée.
/// On mémorise la ligne de base (et non le haut du cadre) : changer la taille
/// du texte ne le décolle donc jamais de sa ligne.
public struct TextItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var page: Int
    public var x: CGFloat
    public var baseline: CGFloat
    public var text: String
    public var size: CGFloat
    public var ink: Ink

    public init(id: UUID = UUID(), page: Int, x: CGFloat, baseline: CGFloat,
                text: String = "", size: CGFloat = 14, ink: Ink = .blue) {
        self.id = id
        self.page = page
        self.x = x
        self.baseline = baseline
        self.text = text
        self.size = size
        self.ink = ink
    }

    public var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
