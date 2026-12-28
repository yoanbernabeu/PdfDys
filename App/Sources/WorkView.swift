import PdfDysCore
import SwiftUI

struct WorkView: View {
    let app: AppModel
    let model: FicheModel

    var body: some View {
        VStack(spacing: 0) {
            bar
            ZStack(alignment: .bottom) {
                Canvas(model: model).id(model.revision)
                VStack(spacing: 12) {
                    if let url = app.exported {
                        done(url)
                    } else if model.suggestsProfile {
                        ProfileSuggestions(app: app, model: model)
                    } else if let notice = model.notice {
                        HStack(spacing: 12) {
                            Text(notice).font(Theme.font(15, .semibold)).foregroundStyle(Theme.ink).padding(.leading, 10)
                            Button("D'accord") { model.notice = nil }.controlSize(.large)
                        }
                        .padding(10).modifier(FloatingBar())
                    } else if model.panel == .maths {
                        MathPanel(model: model)
                    } else if model.panel == .geometry {
                        GeometryPanel(model: model)
                    } else if model.panel == .more {
                        MorePanel(model: model)
                    } else if let math = model.currentMath, math.kind == .expression ? model.editingMathID != nil : !math.options.isEmpty {
                        MathOptions(model: model, item: math)
                    } else if let hint = model.measure ?? model.hint {
                        Text(hint)
                            .font(Theme.font(16, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                            .background(Capsule().fill(Theme.accent))
                            .allowsHitTesting(false)
                    }
                    WritingBar(model: model)
                }
            }
        }
        .background(Theme.desk)
    }

    private var bar: some View {
        HStack(spacing: 2) {
            BarButton(title: "Mes fiches", icon: "square.grid.2x2") { app.close() }
            VStack(alignment: .leading, spacing: 1) {
                Button { app.editedFiche = model.fiche } label: {
                    HStack(spacing: 6) {
                        Text(model.fiche.content.title).font(Theme.font(15, .semibold)).lineLimit(1)
                        Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet)
                    }
                    .foregroundStyle(Theme.ink).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).help("Changer le titre ou la matière")
                Text(model.saveFailed ? "Enregistrement impossible : vérifie l'espace disque" : "Enregistré automatiquement")
                    .font(Theme.font(12)).foregroundStyle(model.saveFailed ? .red : Theme.quiet).lineLimit(1).allowsHitTesting(false)
            }
            .padding(.leading, 8)
            Spacer(minLength: 12)
            pageControls
            BarButton(title: "Réduire", icon: "minus.magnifyingglass") { model.canvas?.zoom(by: 1 / 1.2) }
            BarButton(title: "Agrandir", icon: "plus.magnifyingglass") { model.canvas?.zoom(by: 1.2) }
            BarButton(title: "Imprimer", icon: "printer") { app.printFiche() }.padding(.leading, 10)
            Button { app.startRendering() } label: {
                Text("Rendre").font(Theme.font(16, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 22).frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Theme.accent))
            }
            .buttonStyle(.plain).focusable(false).padding(.leading, 12)
        }
        .padding(.leading, 84) // boutons de la fenêtre
        .padding(.trailing, 14)
        .frame(height: 62)
        .background(TitleBarArea())
        .background(Theme.bar)
    }

    private var pageControls: some View {
        HStack(spacing: 0) {
            if model.pageCount > 1 {
                arrow("chevron.left", "Page précédente", -1)
                Text("Page \(model.visiblePage + 1) sur \(model.pageCount)")
                    .font(Theme.font(13, .semibold)).monospacedDigit().foregroundStyle(Theme.ink).fixedSize()
                arrow("chevron.right", "Page suivante", 1)
            }
            BarButton(title: "Pages", icon: "square.stack") { model.endEditing(); app.isOrganizing = true }
                .help("Changer l'ordre, ajouter, pivoter ou supprimer des pages")
        }
    }

    private func arrow(_ icon: String, _ title: String, _ step: Int) -> some View {
        let isEnabled = (0..<model.pageCount).contains(model.visiblePage + step)
        return Button { model.canvas?.show(page: model.visiblePage + step) } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.35)).frame(width: 40, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).disabled(!isEnabled).accessibilityLabel(title)
    }

    private func done(_ url: URL) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ta fiche est prête à rendre").font(Theme.font(15, .semibold)).foregroundStyle(Theme.ink)
                Text(url.lastPathComponent).font(Theme.font(12)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            if let key = app.exportedKey { Button("Éjecter la clé") { app.eject(key) } }
            Button("Voir le fichier") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Fermer") { app.exported = nil }
        }
        .controlSize(.large)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.barrel))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .frame(maxWidth: 620)
    }
}
