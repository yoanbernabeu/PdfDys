import PdfDysCore
import SwiftUI

/// Tout le reste : tracés moins courants, étiquettes, caractères des langues et des sciences.
struct MorePanel: View {
    let model: FicheModel

    private static let stamps = ["✓", "✗", "Vrai", "Faux", "S", "V", "COD", "COI", "CC", "Adj", "1", "2", "3"]
    private static let letters = ["É", "È", "À", "Ç", "œ", "æ", "«", "»", "ñ", "¿", "¡", "ß", "ä", "ö", "ü", "á", "í", "ó", "ú"]
    private static let science = ["→", "⇌", "₂", "₃", "₄", "₆", "⁺", "⁻", "Δ", "Ω", "µ", "λ", "ρ", "·", "€", "♂", "♀", "↑", "↓"]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                BarButton(title: "Barrer", icon: "strikethrough") { model.choose(.strike) }
                BarButton(title: "Encadrer", icon: "rectangle") { model.choose(.rectangle) }
                BarButton(title: "Crayon", icon: "scribble") { model.choose(.pen) }
                BarButton(title: "Image", icon: "photo") { model.chooseImage() }
                Rectangle().fill(Theme.quiet.opacity(0.25)).frame(width: 1, height: 32).padding(.horizontal, 6)
                HStack(spacing: 2) {
                    ForEach(Self.stamps, id: \.self) { text in
                        key(text, isOn: false, hint: "Poser l'étiquette \(text)") { model.chooseStamp(text) }
                    }
                }
            }
            row(Self.letters)
            row(Self.science)
        }
        .padding(8)
        .modifier(FloatingBar())
    }

    private func row(_ characters: [String]) -> some View {
        HStack(spacing: 2) {
            ForEach(characters, id: \.self) { c in
                key(c, isOn: model.pendingSymbol == c, hint: "Écrire \(c)") { model.insertSymbol(c) }
            }
        }
    }

    private func key(_ text: String, isOn: Bool, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: text.count > 1 ? 14 : 19, weight: .medium))
                .foregroundStyle(isOn ? .white : Theme.ink)
                .frame(minWidth: 44, minHeight: 42)
                .background(RoundedRectangle(cornerRadius: 9).fill(isOn ? Theme.accent : Theme.slot))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).accessibilityLabel(hint)
    }
}
