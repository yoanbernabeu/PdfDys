import PDFKit
import PdfDysCore
import SwiftUI

/// Gros choix : une icône, un titre, une précision.
struct ChoiceRow: View {
    let icon: String
    let title: String
    var detail = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 21, weight: .medium)).foregroundStyle(Theme.accentText).frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.font(16, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(Theme.font(12)).foregroundStyle(Theme.quiet).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 11).fill(Theme.slot.opacity(hovering ? 1 : 0.7)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// « Rendre » : une question, une réponse.
struct RenderView: View {
    let app: AppModel
    @State private var name: String
    @State private var file: URL?
    @Environment(\.dismiss) private var dismiss

    init(app: AppModel) {
        self.app = app
        _name = State(initialValue: String(app.fileName.dropLast(4)))
    }

    private var fullName: String {
        let clean = name.trimmingCharacters(in: .whitespaces).components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "-")
        return (clean.isEmpty ? "Fiche" : clean) + ".pdf"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Rendre ma fiche").font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 6) {
                Text("Nom du fichier").font(Theme.font(13)).foregroundStyle(Theme.quiet)
                TextField("Nom du fichier", text: $name).labelsHidden().textFieldStyle(.roundedBorder).font(Theme.font(15)).controlSize(.large)
            }
            VStack(spacing: 8) {
                ForEach(app.usb.keys.filter { !$0.isReadOnly }) { key in
                    ChoiceRow(icon: "externaldrive.badge.plus", title: "Sur la clé USB", detail: key.name) {
                        if app.export(to: USBKeys.freeURL(for: fullName, in: key.url), key: key) { dismiss() }
                    }
                }
                ChoiceRow(icon: "folder", title: "Dans un dossier", detail: "Pour l'envoyer sur l'ENT, par exemple") {
                    if app.exportWithPanel(name: fullName) { dismiss() }
                }
                if let file {
                    ShareLink(item: file) {
                        Label("Envoyer par mail, AirDrop…", systemImage: "square.and.arrow.up")
                            .font(Theme.font(16, .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else {
                    ChoiceRow(icon: "paperplane", title: "Envoyer", detail: "Mail, AirDrop, Messages") { file = app.temporaryExport(name: fullName) }
                }
            }
            HStack { Spacer(); Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction).controlSize(.large) }
        }
        .padding(28).frame(width: 440).background(Theme.bar)
        .onChange(of: name) { file = nil }
    }
}

struct FicheInfoView: View {
    static let subjects = ["Français", "Maths", "Histoire-Géo", "Anglais", "Espagnol", "Allemand", "Latin", "SVT", "Physique-Chimie", "Technologie",
                           "Arts plastiques", "Musique", "EPS", "Autre"]
    let app: AppModel
    let fiche: Fiche
    @State private var title: String
    @State private var subject: String?
    @Environment(\.dismiss) private var dismiss

    init(app: AppModel, fiche: Fiche) {
        self.app = app
        self.fiche = fiche
        _title = State(initialValue: fiche.content.title)
        _subject = State(initialValue: fiche.content.subject)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Ma fiche").font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
            TextField("Titre", text: $title).textFieldStyle(.roundedBorder).font(Theme.font(16)).controlSize(.large)
            Text("Matière").font(Theme.font(13)).foregroundStyle(Theme.quiet)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Self.subjects, id: \.self) { value in
                    Chip(title: value, isOn: subject == value) { subject = subject == value ? nil : value }
                }
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    app.update(fiche, title: clean.isEmpty ? fiche.content.title : clean, subject: subject)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28).frame(width: 480).background(Theme.bar)
    }
}

struct Chip: View {
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.font(14, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(isOn ? .white : Theme.ink)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(isOn ? Theme.accent : Theme.slot))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Fichiers d'une clé USB ou d'une scannette, avec leur aperçu.
struct USBView: View {
    let app: AppModel
    let key: USBKey
    @State private var files: [URL]?
    /// Dans l'ordre des clics : c'est l'ordre des pages.
    @State var chosen: [URL] = []
    @State private var isPreparing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(key.title).font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
                Text("Clique les pages dans l'ordre. Voici les 25 dernières, la plus récente en premier.").font(Theme.font(13)).foregroundStyle(Theme.quiet)
            }
            Group {
                if let files, files.isEmpty {
                    Text("Aucun PDF ni image ici.").font(Theme.font(15)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let files {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                            ForEach(files, id: \.self) { url in
                                USBFileCard(url: url, showsDate: !key.isScanner, number: chosen.firstIndex(of: url).map { $0 + 1 }) {
                                    if let index = chosen.firstIndex(of: url) { chosen.remove(at: index) } else { chosen.append(url) }
                                }
                            }
                        }
                        .padding(4)
                    }
                } else {
                    ProgressView("Lecture en cours…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 440)
            HStack(spacing: 10) {
                Button("Éjecter") { dismiss(); app.eject(key) }
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(chosen.count > 1 ? "Ouvrir les \(chosen.count) pages" : "Ouvrir") {
                    let urls = chosen
                    guard key.isScanner else { dismiss(); app.open(files: urls); return }
                    isPreparing = true
                    Task {
                        // La fiche s'ouvre sous cette fenêtre, qui se ferme ensuite.
                        await app.open(scannerFiles: urls)
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
            .controlSize(.large)
        }
        .disabled(isPreparing)
        .overlay {
            if isPreparing {
                ProgressView("Je recadre les pages…").font(Theme.font(16, .semibold)).foregroundStyle(Theme.ink).padding(26)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.barrel)).shadow(radius: 10)
            }
        }
        .interactiveDismissDisabled(isPreparing)
        .padding(28).frame(width: 720).background(Theme.bar)
        .task { let key = key; files = await Task.detached { USBKeys.files(in: key.url, isScanner: key.isScanner) }.value }
    }
}

private struct USBFileCard: View {
    let url: URL
    let showsDate: Bool
    let number: Int?
    let action: () -> Void
    @State private var image: CGImage?
    @State private var date: Date?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.desk)
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().padding(8)
                    } else {
                        Image(systemName: "doc").font(.system(size: 26)).foregroundStyle(Theme.quiet)
                    }
                }
                .frame(height: 158)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent, lineWidth: number == nil ? 0 : 3))
                .overlay(alignment: .topTrailing) {
                    if let number {
                        Text("\(number)").font(Theme.font(15, .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Circle().fill(Theme.accent)).padding(6)
                    }
                }
                Text(url.deletingPathExtension().lastPathComponent).font(Theme.font(12, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                if showsDate { Text(date?.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr"))) ?? " ")
                    .font(Theme.font(11)).foregroundStyle(Theme.quiet) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task {
            let url = url
            (image, date) = await Task.detached { (Self.preview(url), (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) }.value
        }
    }

    nonisolated private static func preview(_ url: URL) -> CGImage? {
        if url.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { return nil }
            return withExtendedLifetime(document) { PageRendering.image(page: page, items: [], width: 320) }
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 400] as CFDictionary)
    }
}
