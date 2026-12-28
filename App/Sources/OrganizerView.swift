import PdfDysCore
import SwiftUI

/// Toutes les pages de la fiche : ordre, ajout, suppression.
struct OrganizerView: View {
    let app: AppModel
    let model: FicheModel
    @State private var selected: String?
    @State private var isScanning = false
    @Environment(\.dismiss) private var dismiss

    private var index: Int? { model.pages.firstIndex { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pages").font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
                Text("Glisse une page pour changer l'ordre. Tes réponses suivent leur page.").font(Theme.font(14)).foregroundStyle(Theme.quiet)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(Array(model.pages.enumerated()), id: \.element.id) { index, page in cell(index, page) }
                }
                .padding(4)
            }
            .frame(height: 400)
            .dropDestination(for: URL.self) { urls, _ in
                add(files: urls)
                return true
            }
            if let notice = model.notice { Text(notice).font(Theme.font(14, .semibold)).foregroundStyle(.red) }
            HStack(spacing: 0) {
                BarButton(title: "Annuler", icon: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndoPages)
                line
                action("Avant", "arrow.left", index.map { $0 > 0 } ?? false) { model.movePage($0, to: $0 - 1) }
                action("Après", "arrow.right", index.map { $0 < model.pageCount - 1 } ?? false) { model.movePage($0, to: $0 + 1) }
                action("Pivoter", "rotate.right", index.map(model.canTransform) ?? false) { model.rotatePage($0) }
                action(index.map(model.isCleaned) == true ? "Scan d'origine" : "Nettoyer", "wand.and.stars", index.map(model.canClean) ?? false) { model.toggleCleaning($0) }
                action("Supprimer", "trash", index != nil && model.pageCount > 1) { i in
                    model.removePage(i)
                    selected = model.pages[min(i, model.pageCount - 1)].id
                }
                if model.isCleaning { ProgressView().controlSize(.small).padding(.leading, 8) }
                Spacer()
            }
            .padding(6).background(RoundedRectangle(cornerRadius: 12).fill(Theme.barrel))
            if let index, !model.canTransform(index), !model.isCleaning {
                Text("Pivoter et nettoyer sont possibles seulement avant d'écrire sur la page.").font(Theme.font(12)).foregroundStyle(Theme.quiet)
            }
            HStack(spacing: 10) {
                Button { add(files: app.pickFiles()) } label: { Label("Ajouter des fichiers", systemImage: "plus") }
                Button { isScanning = true } label: { Label("Caméra", systemImage: "camera.viewfinder") }
                Menu("Feuille à carreaux ou blanche") {
                    ForEach(SheetKind.allCases, id: \.self) { kind in Button(kind.label) { model.addSheet(kind); selectLast() } }
                }
                .fixedSize()
                Spacer()
                Button("Terminé") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(26).frame(width: 820).background(Theme.bar)
        .sheet(isPresented: $isScanning) {
            CameraView { pages in
                model.addPages(pages)
                selectLast()
            }
        }
        .onAppear { selected = model.pages[min(model.visiblePage, model.pageCount - 1)].id }
    }

    private var line: some View { Rectangle().fill(Theme.quiet.opacity(0.25)).frame(width: 1, height: 32).padding(.horizontal, 6) }

    private func selectLast() { selected = model.pages.last?.id }

    private func add(files: [URL]) {
        guard !files.isEmpty else { return }
        model.addFiles(files)
        selectLast()
    }

    private func action(_ title: String, _ icon: String, _ isEnabled: Bool, _ body: @escaping (Int) -> Void) -> some View {
        BarButton(title: title, icon: icon) { if let index { body(index) } }.disabled(!isEnabled || model.isCleaning)
    }

    private func cell(_ index: Int, _ page: PageSource) -> some View {
        let isOn = page.id == selected
        return VStack(spacing: 6) {
            Thumbnail(model: model, index: index, page: page).frame(height: 165)
            Text("\(index + 1)").font(Theme.font(15, .bold)).monospacedDigit().foregroundStyle(isOn ? .white : Theme.ink)
                .frame(minWidth: 30, minHeight: 24).background(Capsule().fill(isOn ? Theme.accent : .clear))
        }
        .padding(8).frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(isOn ? Theme.accent.opacity(0.18) : Theme.slot))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: isOn ? 2 : 0))
        .contentShape(Rectangle())
        .onTapGesture { selected = page.id }
        .draggable(page.id)
        .dropDestination(for: String.self) { ids, _ in
            guard let from = model.pages.firstIndex(where: { $0.id == ids.first }), from != index else { return false }
            selected = model.pages[from].id
            model.movePage(from, to: index)
            return true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1)")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selected = page.id }
    }
}

private struct Thumbnail: View {
    let model: FicheModel
    let index: Int
    let page: PageSource
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit().shadow(color: .black.opacity(0.25), radius: 3, y: 1) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: page) {
            guard let current = model.pages.firstIndex(of: page), let source = model.pdf.page(at: current) else { return }
            image = PageRendering.image(page: source, items: model.items.filter { $0.page == current }, marks: model.marks.filter { $0.page == current },
                                        maths: model.maths.filter { $0.page == current }, width: 260)
        }
    }
}
