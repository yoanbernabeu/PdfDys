import PdfDysCore
import SwiftUI

/// Tout ce qu'il faut pour les maths, rangé derrière un seul bouton de la barre.
struct MathPanel: View {
    let model: FicheModel

    private static let symbols = ["×", "÷", "=", "≠", "≈", "<", ">", "≤", "≥", "±", "²", "³", "√", "π", "°", "%", "∈", "⊥", "∥", "α"]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(Self.symbols, id: \.self) { symbol in
                    Button { model.insertSymbol(symbol) } label: {
                        Text(symbol).font(.system(size: 20, weight: .medium))
                            .foregroundStyle(model.pendingSymbol == symbol ? .white : Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 9)
                                .fill(model.pendingSymbol == symbol ? Theme.accent : Theme.slot))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable(false)
                    .accessibilityLabel("Écrire \(symbol)")
                }
            }
            HStack(spacing: 0) {
                tile("Fraction", icon: { FractionIcon() }) { model.addPart(.fraction) }
                tile("Puissance", "textformat.superscript") { model.addPart(.power) }
                tile("Racine", "x.squareroot") { model.addPart(.root) }
                separator
                tile("Addition", "plus") { model.place(.addition) }
                tile("Soustraction", "minus") { model.place(.subtraction) }
                tile("Multiplication", "multiply") { model.place(.multiplication) }
                tile("Division", "divide") { model.place(.division) }
                separator
                tile("Tableau", "tablecells") { model.place(.table) }
                tile("Repère", "move.3d") { model.place(.axes) }
                tile("Droite graduée", "ruler") { model.place(.numberLine) }
                tile("Courbe", Tool.curve.icon) { model.choose(.curve) }
            }
        }
        .padding(8)
        .modifier(FloatingBar())
    }

    private var separator: some View {
        Rectangle().fill(Theme.quiet.opacity(0.25)).frame(width: 1, height: 32).padding(.horizontal, 5)
    }

    private func tile(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        BarButton(title: title, icon: icon, action: action)
    }

    private func tile(_ title: String, icon: () -> FractionIcon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon().frame(height: 20)
                Text(title).font(Theme.font(11))
            }
            .foregroundStyle(Theme.ink).frame(minWidth: 62, minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

private struct FractionIcon: View {
    var body: some View {
        VStack(spacing: 1) {
            Text("1"); Rectangle().frame(width: 11, height: 1.5); Text("2")
        }
        .font(.system(size: 9, weight: .bold, design: .rounded))
        .accessibilityHidden(true)
    }
}

/// Réglages de l'objet de maths choisi, juste au-dessus de la barre.
struct MathOptions: View {
    let model: FicheModel
    let item: MathItem

    var body: some View {
        HStack(spacing: 6) {
            if item.kind == .expression {
                chip("Fraction") { model.addPart(.fraction) }
                chip("Puissance") { model.addPart(.power) }
                chip("Racine") { model.addPart(.root) }
                Text("Tab : case suivante").font(Theme.font(13)).foregroundStyle(Theme.quiet).padding(.horizontal, 8)
            }
            ForEach(Array(item.options.enumerated()), id: \.offset) { _, option in
                chip(title(option)) { model.applyMath(option) }
            }
        }
        .padding(6)
        .modifier(FloatingBar())
    }

    private func title(_ option: MathItem.Option) -> String {
        switch option {
        case .addNumber: "+ Nombre"
        case .removeNumber: "− Nombre"
        case .addColumn: "+ Colonne"
        case .removeColumn: "− Colonne"
        case .addRow: "+ Ligne"
        case .removeRow: "− Ligne"
        case .longer: "Agrandir"
        case .shorter: "Réduire"
        case .shiftLeft: "Commencer à \((item.origin - 1) * (item.step ?? 1))"
        case .shiftRight: "Commencer à \((item.origin + 1) * (item.step ?? 1))"
        case .step: "De \(item.step ?? 1) en \(item.step ?? 1)"
        case .quadrant: item.rows == 1 ? "Avec les négatifs" : "Sans les négatifs"
        case .split: item.rows == 1 ? "Partager l'unité" : "Partagée en \(item.rows)"
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.font(14, .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.slot))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

/// L'habillage commun de tout ce qui flotte au-dessus de la feuille.
struct FloatingBar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bar))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.quiet.opacity(0.25)))
            .compositingGroup()
            .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
    }
}
