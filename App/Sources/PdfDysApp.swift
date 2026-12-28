import AppKit
import Observation
import PdfDysCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var current: FicheModel?
    private(set) var recents: [Fiche] = []
    var exported: URL?
    var error: String?
    var isDropping = false
    var isEditingProfile = false
    var isRendering = false
    var isScanning = false
    var isOrganizing = false
    var editedFiche: Fiche?
    var openedKey: USBKey?
    var exportedKey: USBKey?
    var query = ""
    var subject: String?
    let usb = USBKeys()
    let updater: Updater
    /// L'élève fait quelque chose : ce n'est pas le moment de fermer l'app.
    var isBusy: Bool { current != nil || isScanning || isEditingProfile || openedKey != nil || editedFiche != nil }
    var shownFiches: [Fiche] {
        recents.filter { (subject == nil || $0.content.subject == subject) && (query.isEmpty || $0.content.title.localizedStandardContains(query)) }
    }
    var profile: Profile {
        didSet { defaults.set(try? JSONEncoder().encode(profile), forKey: "profile") }
    }
    @ObservationIgnored private let store: FicheStore
    @ObservationIgnored private let defaults: UserDefaults

    init(store: FicheStore = .standard, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        updater = Updater(defaults: defaults)
        profile = defaults.data(forKey: "profile").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } ?? Profile()
        recents = store.all()
    }

    func chooseFile() { open(files: pickFiles()) }

    /// PDF et images, dans l'ordre des noms : « page 2 » avant « page 10 ».
    func pickFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .image]
        panel.allowsMultipleSelection = true
        panel.message = "Tu peux choisir plusieurs fichiers à la fois."
        panel.prompt = "Ouvrir"
        return panel.runModal() == .OK ? Self.sorted(panel.urls) : []
    }

    static func sorted(_ urls: [URL]) -> [URL] {
        urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func open(file url: URL) { open(files: [url]) }

    func open(files urls: [URL], checksOrder: Bool = true) {
        guard !urls.isEmpty else { return }
        close() // enregistre d'abord : la même fiche est peut-être déjà ouverte
        let known = Set(store.all().map(\.url.lastPathComponent))
        attempt {
            let fiche = try store.importFiles(at: urls)
            open(fiche)
            // Plusieurs fichiers réunis pour la première fois : on montre l'ordre obtenu.
            if checksOrder, urls.count > 1, !known.contains(fiche.url.lastPathComponent) { isOrganizing = true }
        }
    }

    private var today: String { Date.now.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))) }

    /// Pages d'une scannette : la table autour de la feuille est coupée, la page redressée.
    func open(scannerFiles urls: [URL]) async {
        guard !urls.isEmpty else { return }
        close()
        let known = Set(store.all().map(\.url.lastPathComponent)), store = store, title = "Scan du \(today)"
        do {
            let fiche = try await Task.detached {
                var fiche = try store.importFiles(at: urls)
                // « IMAG0141 » ne dit rien à l'élève.
                if !known.contains(fiche.url.lastPathComponent) { fiche.content.title = title; try store.save(fiche) }
                return try store.cleanPages(of: fiche)
            }.value
            open(fiche)
            if urls.count > 1, !known.contains(fiche.url.lastPathComponent) { isOrganizing = true }
        } catch { self.error = error.localizedDescription }
    }

    /// Pages prises avec la caméra.
    func open(scans pages: [Data]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        attempt {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let urls = try pages.enumerated().map { index, data in
                let url = folder.appendingPathComponent(index == 0 ? "Scan du \(today).pdf" : "\(index).pdf")
                try data.write(to: url)
                return url
            }
            open(files: urls, checksOrder: false)
        }
    }

    func open(_ fiche: Fiche) {
        close()
        attempt { 
            let model = try FicheModel(fiche: fiche, store: store)
            current = model
        }
    }

    func close() {
        current?.endEditing()
        current?.saveNow()
        current = nil
        exported = nil
        recents = store.all()
    }

    func trash(_ fiche: Fiche) {
        attempt { try store.trash(fiche) }
        recents = store.all()
    }

    func update(_ fiche: Fiche, title: String, subject: String?) {
        if let current, current.fiche.url == fiche.url {
            current.rename(title, subject: subject)
        } else {
            var fiche = fiche
            fiche.content.title = title
            fiche.content.subject = subject
            attempt { try store.save(fiche) }
        }
        recents = store.all()
    }

    // MARK: Rendre

    var fileName: String {
        guard let content = current?.fiche.content else { return "Fiche.pdf" }
        return profile.fileName(title: content.title, subject: content.subject)
    }

    func startRendering() {
        current?.endEditing()
        exported = nil
        isRendering = true
    }

    @discardableResult
    func export(to url: URL, key: USBKey? = nil) -> Bool {
        guard let data = current?.exportedPDF() else { return false }
        do {
            try data.write(to: url, options: .atomic)
            exportedKey = key
            exported = url
            return true
        } catch {
            isRendering = false
            self.error = "Le fichier n'a pas pu être enregistré. Vérifie qu'il reste de la place, puis recommence."
            return false
        }
    }

    func exportWithPanel(name: String) -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = name
        panel.prompt = "Enregistrer"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return export(to: url)
    }

    /// Fichier d'envoi, dans un dossier temporaire que macOS vide seul.
    func temporaryExport(name: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard let data = current?.exportedPDF(), (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        let url = folder.appendingPathComponent(name)
        return (try? data.write(to: url)) == nil ? nil : url
    }

    func eject(_ key: USBKey) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: key.url)
            exported = nil
            exportedKey = nil
            current?.notice = "Tu peux retirer la clé."
        } catch { self.error = "La clé est encore utilisée. Ferme les fichiers ouverts, puis recommence." }
    }

    func printFiche() {
        guard let current, let data = current.exportedPDF(), let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let name = fileName
        guard let operation = Printing.operation(pdf: data, title: String(name.dropLast(4))) else {
            error = "La fiche n'a pas pu être préparée pour l'impression. Essaie avec « Rendre », puis imprime le PDF."
            return
        }
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        AppModel.shared.updater.checkIfDue()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { AppModel.shared.close() }
}

@main
struct PdfDysApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel.shared

    var body: some Scene {
        Window("PdfDys", id: "main") {
            RootView(app: app).frame(minWidth: 1250, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Rechercher une mise à jour…") { Task { await app.updater.checkFromMenu() } }
                Toggle("Vérifier chaque jour", isOn: Bindable(app.updater).isAutomatic)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Mon profil…") { app.isEditingProfile = true }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("Ouvrir une fiche…") { app.chooseFile() }.keyboardShortcut("o")
                Button("Scanner avec la caméra…") { app.isScanning = true }
                Button("Rendre…") { app.startRendering() }.keyboardShortcut("e").disabled(app.current == nil)
            }
            CommandGroup(replacing: .printItem) {
                Button("Imprimer…") { app.printFiche() }.keyboardShortcut("p").disabled(app.current == nil)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Annuler") { app.current?.undo() }.keyboardShortcut("z").disabled(app.current?.canUndo != true)
                Button("Rétablir") { app.current?.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(after: .pasteboard) {
                Button("Dupliquer") { app.current?.duplicate() }.keyboardShortcut("d").disabled(app.current?.hasSelection != true)
            }
            CommandGroup(before: .toolbar) {
                Button("Agrandir") { app.current?.canvas?.zoom(by: 1.2) }.keyboardShortcut("+")
                Button("Réduire") { app.current?.canvas?.zoom(by: 1 / 1.2) }.keyboardShortcut("-")
            }
        }
    }
}

struct RootView: View {
    @Bindable var app: AppModel

    var body: some View {
        Group {
            if let model = app.current {
                WorkView(app: app, model: model).id(model.fiche.id)
            } else {
                HomeView(app: app)
            }
        }
        .ignoresSafeArea()
        .onOpenURL { app.open(file: $0) }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            app.open(files: AppModel.sorted(urls))
            return true
        } isTargeted: { app.isDropping = $0 }
        .sheet(isPresented: $app.isEditingProfile) { ProfileView(app: app) }
        .sheet(isPresented: $app.isRendering) { RenderView(app: app) }
        .sheet(isPresented: $app.isScanning) { CameraView { app.open(scans: $0) } }
        .sheet(isPresented: $app.isOrganizing) { if let model = app.current { OrganizerView(app: app, model: model) } }
        .sheet(item: $app.editedFiche) { FicheInfoView(app: app, fiche: $0) }
        .sheet(item: $app.openedKey) { USBView(app: app, key: $0) }
        .alert("Impossible de continuer", isPresented: Binding(
            get: { app.error != nil }, set: { if !$0 { app.error = nil } })) {
                Button("D'accord") {}
            } message: { Text(app.error ?? "") }
    }
}
