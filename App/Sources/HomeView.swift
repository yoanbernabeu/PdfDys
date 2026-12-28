import PDFKit
import PdfDysCore
import SwiftUI

struct HomeView: View {
    @Bindable var app: AppModel
    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 220), spacing: 30, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Text(app.recents.isEmpty ? "Ouvre ta première fiche" : "Quelle fiche aujourd'hui ?")
                        .font(Theme.font(32, .bold)).foregroundStyle(Theme.ink)
                    Spacer()
                    profileButton
                }
                UpdateBanner(app: app)
                sources
                if app.recents.count > 4 || app.recents.contains(where: { $0.content.subject != nil }) { filters }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
                    newSheet
                    ForEach(app.shownFiches) { fiche in
                        Button { app.open(fiche) } label: { SheetCard(fiche: fiche) }
                            .buttonStyle(.plain)
                            
                            .contextMenu {
                                Button("Titre et matière…") { app.editedFiche = fiche }
                                Button("Mettre à la corbeille", role: .destructive) { app.trash(fiche) }
                            }
                    }
                }
            }
            .padding(.horizontal, 48).padding(.top, 64).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .top) { TitleBarArea().frame(height: 40) }
        .background(Theme.desk)
    }

    /// Les autres façons d'apporter une fiche.
    private var sources: some View {
        HStack(spacing: 10) {
            ForEach(app.usb.keys) { key in
                source(key.title, key.isScanner ? "scanner" : "externaldrive") { app.openedKey = key }
            }
            source("Scanner avec la caméra", "camera.viewfinder") { app.isScanning = true }
        }
    }

    private func source(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(Theme.font(14, .semibold)).lineLimit(1).foregroundStyle(Theme.ink)
                .padding(.horizontal, 15).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 11).fill(Theme.bar)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var filters: some View {
        let used = FicheInfoView.subjects.filter { s in app.recents.contains { $0.content.subject == s } }
        return HStack(spacing: 8) {
            TextField("Chercher une fiche", text: $app.query).textFieldStyle(.roundedBorder).font(Theme.font(15)).controlSize(.large).frame(width: 220)
            if !used.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(title: "Toutes", isOn: app.subject == nil) { app.subject = nil }
                        ForEach(used, id: \.self) { s in Chip(title: s, isOn: app.subject == s) { app.subject = app.subject == s ? nil : s } }
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var profileButton: some View {
        Button { app.isEditingProfile = true } label: {
            HStack(spacing: 9) {
                Image(systemName: "person.crop.circle").font(.system(size: 20))
                Text(app.profile.isEmpty ? "Ajouter mon nom et ma classe"
                     : [app.profile.fullName, app.profile.className].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(Theme.font(15, .semibold)).lineLimit(1)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 11).fill(Theme.bar))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Mon profil")
    }

    private var newSheet: some View {
        Button { app.chooseFile() } label: {
            VStack(spacing: 14) {
                Image(systemName: "plus").font(.system(size: 38, weight: .semibold))
                Text("Ouvrir une fiche").font(Theme.font(17, .semibold))
                Text("ou dépose-la ici").font(Theme.font(14)).foregroundStyle(Theme.quiet)
            }
            .foregroundStyle(Theme.accentText)
            .frame(maxWidth: .infinity).frame(height: 268)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.barrel.opacity(app.isDropping ? 1 : 0.45)))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Theme.accentText, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SheetCard: View {
    let fiche: Fiche
    @State private var image: CGImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .shadow(color: .black.opacity(hovering ? 0.28 : 0.16), radius: hovering ? 9 : 5, y: 3)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 268)
            Text(fiche.content.title).font(Theme.font(15, .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            Text((fiche.content.subject.map { $0 + ", " } ?? "") + fiche.content.modified.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr"))))
                .font(Theme.font(12)).foregroundStyle(Theme.quiet)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task {
            let fiche = fiche
            image = await Task.detached {
                guard let pdf = fiche.document(), let page = pdf.page(at: 0) else { return nil }
                return PageRendering.image(page: page, items: fiche.content.items.filter { $0.page == 0 },
                                           marks: fiche.content.marks.filter { $0.page == 0 },
                                           maths: fiche.content.maths.filter { $0.page == 0 }, width: 440)
            }.value
        }
    }
}
