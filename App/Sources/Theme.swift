import AppKit
import PdfDysCore
import SwiftUI

enum Theme {
    /// Le bureau sur lequel la feuille est posée.
    static let nsDesk = dynamic(0xDCE4EE, 0x1F2530)
    static let desk = Color(nsColor: nsDesk)
    static let bar = Color(nsColor: dynamic(0xF6F9FC, 0x2A313E))
    static let ink = Color(nsColor: dynamic(0x1B2A4A, 0xE8EEF8))
    static let quiet = Color(nsColor: dynamic(0x53617B, 0xA5B1C6))
    static let accent = Color(nsColor: Ink.blue.color)
    static let accentText = Color(nsColor: dynamic(0x1C40BF, 0x9DB4FF))
    static let barrel = Color(nsColor: dynamic(0xFFFFFF, 0x3A4355))
    static let slot = Color(nsColor: dynamic(0xE3E9F2, 0x262D39))

    private static func dynamic(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let v = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                           blue: CGFloat(v & 255) / 255, alpha: 1)
        }
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Bouton avec icône et libellé, cible de 44 points au minimum.
struct BarButton: View {
    let title: String
    let icon: String
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
                Text(title).font(Theme.font(11))
            }
            .foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.35))
            .padding(.horizontal, 8)
            .frame(minWidth: 62, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.slot.opacity(hovering && isEnabled ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
    }
}
