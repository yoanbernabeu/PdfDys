import AppKit
import Observation
import PdfDysCore
import Security
import SwiftUI

/// Cherche une nouvelle version au plus une fois par jour, et l'installe en un clic depuis l'accueil.
@MainActor @Observable
final class Updater {
    enum Status: Equatable { case idle, downloading, ready(URL), failed(String) }

    private(set) var available: Release?
    private(set) var status = Status.idle
    var isAutomatic: Bool {
        didSet { defaults.set(isAutomatic, forKey: "updates.automatic"); if isAutomatic { checkIfDue() } }
    }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bundle = Bundle.main

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isAutomatic = defaults.object(forKey: "updates.automatic") as? Bool ?? true
    }

    private var version: AppVersion? { (bundle.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) }

    func checkIfDue() {
        guard isAutomatic, UpdateCheck.isDue(last: defaults.object(forKey: "updates.last") as? Date) else { return }
        Task { try? await check() }
    }

    private func check() async throws {
        guard status != .downloading, let version else { return }
        let latest = try await UpdateCheck.latest()
        defaults.set(Date.now, forKey: "updates.last")
        offer(latest.flatMap { $0.version > version ? $0 : nil })
    }

    func offer(_ release: Release?) {
        if release != available { status = .idle }
        available = release
    }

    /// Depuis le menu : répond toujours, même s'il n'y a rien de neuf.
    func checkFromMenu() async {
        let alert = NSAlert()
        do {
            try await check()
            if let available {
                alert.messageText = "PdfDys \(available.version) est disponible"
                alert.informativeText = "Tu peux l'installer depuis l'accueil."
            } else {
                alert.messageText = "PdfDys est à jour"
                alert.informativeText = "Tu as la version \(version?.description ?? "la plus récente")."
            }
        } catch {
            alert.messageText = "Impossible de chercher une mise à jour"
            alert.informativeText = "Vérifie la connexion à Internet, puis recommence."
        }
        alert.runModal()
    }

    func dismiss() { offer(nil) }

    /// `isBusy` est relu après le téléchargement : si l'élève a ouvert une fiche entre-temps, l'app reste ouverte.
    func install(isBusy: @escaping () -> Bool) {
        guard let available, status != .downloading else { return }
        if case .ready(let app) = status { return replace(with: app) }
        let current = bundle.bundleURL
        guard FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            status = .failed("L'installation demande un adulte : ce Mac protège le dossier de l'app.")
            return
        }
        status = .downloading
        Task {
            do {
                let app = try await Self.download(available, like: Self.identity(of: current))
                status = .ready(app)
                if !isBusy() { replace(with: app) }
            } catch {
                status = .failed("La mise à jour n'a pas pu être installée. Tu peux continuer avec cette version.")
            }
        }
    }

    private func replace(with app: URL) {
        do {
            try Self.swap(bundle.bundleURL, with: app, after: ProcessInfo.processInfo.processIdentifier)
            NSApp.terminate(nil)
        } catch { status = .failed("La mise à jour n'a pas pu être installée. Tu peux continuer avec cette version.") }
    }

    // MARK: Téléchargement et remplacement

    enum Failure: Error { case download, notTheSameApp, tool(String) }

    /// Ce qui identifie l'app installée : son nom interne et son certificat.
    nonisolated static func identity(of app: URL) throws -> SecRequirement {
        var code: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement else { throw Failure.notTheSameApp }
        return requirement
    }

    nonisolated static func download(_ release: Release, like identity: SecRequirement) async throws -> URL {
        let (file, response) = try await URLSession.shared.download(from: release.zip)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }
        return try unpack(file, version: release.version, like: identity)
    }

    /// Décompresse et vérifie : même app, même certificat, version annoncée.
    nonisolated static func unpack(_ zip: URL, version: AppVersion, like identity: SecRequirement) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PdfDys-\(UUID().uuidString)")
        do {
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
            let app = folder.appendingPathComponent("PdfDys.app")
            var code: SecStaticCode?
            let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
                  SecStaticCodeCheckValidity(code, flags, identity) == errSecSuccess,
                  let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                  (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == version else { throw Failure.notTheSameApp }
            return app
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Un petit script attend la fermeture de l'app, la remplace et la rouvre. Il lui survit, donc on ne l'attend pas.
    /// La copie se fait à côté : l'ancienne version n'est retirée que quand la nouvelle est prête.
    @discardableResult
    nonisolated static func swap(_ old: URL, with new: URL, after pid: Int32, opener: String = "/usr/bin/open") throws -> Process {
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        NEXT="$(dirname "$2")/.PdfDys.nouveau.app"; LAST="$(dirname "$2")/.PdfDys.ancien.app"
        rm -rf "$NEXT" "$LAST"
        if ditto "$3" "$NEXT" && mv "$2" "$LAST"; then
            xattr -dr com.apple.quarantine "$NEXT" 2>/dev/null
            mv "$NEXT" "$2" || mv "$LAST" "$2"
        fi
        rm -rf "$NEXT" "$(dirname "$3")"
        [ -d "$2" ] && rm -rf "$LAST"
        "$4" "$2"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "maj", String(pid), old.path, new.path, opener]
        try process.run()
        return process
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.tool(tool) }
    }
}

/// Sur l'accueil seulement : une mise à jour ne dérange jamais pendant une fiche.
struct UpdateBanner: View {
    let app: AppModel
    private var updater: Updater { app.updater }

    var body: some View {
        if let release = updater.available {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PdfDys \(release.version.description) est disponible").font(Theme.font(15, .semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(Theme.font(13)).foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 20)
                if updater.status == .downloading {
                    ProgressView().controlSize(.small).padding(.horizontal, 20)
                } else {
                    Button("Voir les nouveautés") { NSWorkspace.shared.open(release.page) }
                        .buttonStyle(.plain).font(Theme.font(14, .semibold)).foregroundStyle(Theme.accentText).frame(height: 44)
                    Button { updater.install { app.isBusy } } label: {
                        Text("Installer").font(Theme.font(15, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 11).fill(Theme.accent)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button { updater.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.quiet)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Plus tard").accessibilityLabel("Plus tard")
                }
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bar))
        }
    }

    private var detail: String {
        switch updater.status {
        case .idle: "L'app se ferme et se rouvre toute seule. Tes fiches sont gardées."
        case .downloading: "Téléchargement…"
        case .ready: "Prête. L'app va se fermer et se rouvrir."
        case .failed(let message): message
        }
    }
}
