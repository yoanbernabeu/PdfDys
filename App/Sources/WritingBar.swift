import PdfDysCore
import SwiftUI

/// Outils, couleur, taille et actions : une seule barre, toujours au même endroit.
/// Les actions restent visibles sans sélection, pour que rien ne bouge sous le curseur.
struct WritingBar: View {
    let model: FicheModel

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                BarButton(title: "Annuler", icon: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
                BarButton(title: "Rétablir", icon: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
            }
            separator
            HStack(spacing: 0) {
                ForEach(Tool.bar, id: \.self) { tool in toolButton(tool) }
                panelButton("Maths", "function", .maths, Tool.maths)
                panelButton("Géométrie", "triangle", .geometry, Tool.geometry)
                panelButton("Plus", "ellipsis.circle", .more, Tool.more)
            }
            separator
            HStack(spacing: 0) {
                ForEach(Ink.allCases, id: \.self) { ink in swatch(ink) }
            }
            separator
            sizeStepper
            separator
            HStack(spacing: 0) {
                BarButton(title: "Dupliquer", icon: "plus.square.on.square") { model.duplicate() }
                BarButton(title: "Supprimer", icon: "trash") { model.deleteCurrent() }
            }
            .disabled(!model.hasSelection)
        }
        .padding(.horizontal, 10)
        .frame(height: 60)
        .modifier(FloatingBar())
        .padding(.bottom, 16)
    }

    private var sizeStepper: some View {
        HStack(spacing: 0) {
            stepButton("minus", "Plus petit", -1, isEnabled: model.size > model.sizes.first!)
            VStack(spacing: 1) {
                Text("\(Int(model.size))")
                    .font(Theme.font(18, .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: model.size))
                    .animation(.snappy(duration: 0.15), value: model.size)
                Text(model.sizeLabel).font(Theme.font(11)).foregroundStyle(Theme.quiet)
            }
            .frame(width: 56)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.sizeLabel) \(Int(model.size))")
            stepButton("plus", "Plus grand", 1, isEnabled: model.size < model.sizes.last!)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.slot))
    }

    private func stepButton(_ icon: String, _ title: String, _ direction: Int, isEnabled: Bool) -> some View {
        Button { model.stepSize(direction) } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.35))
                .frame(width: 44, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled) // maintenir pour continuer
        .focusable(false)
        .disabled(!isEnabled)
        .help(title)
        .accessibilityLabel(title)
    }

    private func panelButton(_ title: String, _ icon: String, _ panel: Panel, _ tools: [Tool]) -> some View {
        let isOn = model.panel == panel || model.panel == nil && tools.contains(model.tool)
        return Button { model.toggle(panel) } label: { barLabel(title, icon, isOn: isOn) }
            .buttonStyle(.plain)
            .focusable(false)
            .help(panel == .maths ? "Fractions, opérations, repère, courbe" : panel == .geometry ? "Figures, symétries, solides" : "Barrer, encadrer, dessiner, étiquettes, caractères spéciaux")
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func barLabel(_ title: String, _ icon: String, isOn: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
            Text(title).font(Theme.font(11))
        }
        .foregroundStyle(isOn ? .white : Theme.ink)
        .frame(width: 55, height: 46)
        .background(RoundedRectangle(cornerRadius: 10).fill(isOn ? Theme.accent : .clear))
        .contentShape(Rectangle())
    }

    private func toolButton(_ tool: Tool) -> some View {
        let isOn = model.tool == tool && model.panel == nil
        return Button { model.choose(tool) } label: {
            barLabel(tool.title, tool.icon, isOn: isOn)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(tool.hint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var separator: some View {
        Rectangle().fill(Theme.quiet.opacity(0.25)).frame(width: 1, height: 32)
    }

    private func swatch(_ ink: Ink) -> some View {
        let isOn = model.ink == ink
        return Button { model.setInk(ink) } label: {
            Circle().fill(Color(nsColor: model.isHighlighting ? ink.highlightColor : ink.color))
                .overlay(Circle().strokeBorder(.white.opacity(0.35))) // le noir reste visible en mode sombre
                .frame(width: 24, height: 24)
                .padding(4)
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2).opacity(isOn ? 1 : 0))
                .frame(width: 44, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(model.isHighlighting ? ink.highlightLabel : ink.label)
        .accessibilityLabel(model.isHighlighting ? ink.highlightLabel : ink.label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
