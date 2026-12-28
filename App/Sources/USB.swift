import AppKit
import DiskArbitration
import Observation
import UniformTypeIdentifiers

struct USBKey: Identifiable, Equatable {
    let url: URL
    let name: String
    var isReadOnly = false
    /// Une scannette range ses images dans un dossier DCIM, comme un appareil photo.
    var isScanner = false
    var title: String { "\(isScanner ? "Scannette" : "Clé USB") « \(name) »" }
    var id: URL { url }
}

/// Clés USB et scannettes branchées, tenues à jour quand on en branche ou retire une.
@MainActor @Observable
final class USBKeys {
    private(set) var keys: [USBKey] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        let wanted: Set<URLResourceKey> = [.volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsReadOnlyKey, .volumeIsLocalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(wanted), options: .skipHiddenVolumes) ?? []
        keys = urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: wanted), v.volumeIsLocal == true,
                  v.volumeIsRemovable == true || v.volumeIsEjectable == true else { return nil }
            let isScanner = FileManager.default.fileExists(atPath: url.appendingPathComponent("DCIM").path)
            let isReadOnly = v.volumeIsReadOnly == true
            // Une image disque téléchargée est aussi en lecture seule, mais ce n'est pas une clé.
            if isReadOnly, !isScanner, Self.isDiskImage(url) { return nil }
            return USBKey(url: url, name: v.volumeName ?? url.lastPathComponent, isReadOnly: isReadOnly, isScanner: isScanner)
        }
    }

    private static func isDiskImage(_ url: URL) -> Bool {
        guard let session = DASessionCreate(nil), let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL),
              let info = DADiskCopyDescription(disk) as? [CFString: Any] else { return true }
        return info[kDADiskDescriptionDeviceProtocolKey] as? String == "Virtual Interface"
    }

    /// Les derniers PDF et images de la clé, du plus récent au plus ancien.
    nonisolated static func files(in root: URL, isScanner: Bool = false, limit: Int = 25) -> [URL] {
        let keys: [URLResourceKey] = [.contentTypeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [(url: URL, date: Date)] = []
        var seen = 0
        for case let url as URL in walker {
            seen += 1
            if seen > 20_000 { break }
            if walker.level > 5 { walker.skipDescendants() }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, let type = v.contentType,
                  type.conforms(to: .pdf) || type.conforms(to: .image) else { continue }
            found.append((url, v.contentModificationDate ?? .distantPast))
        }
        return found.sorted { a, b in
            // L'horloge d'une scannette repart à zéro quand sa pile se vide : seul le numéro du fichier est fiable.
            if isScanner {
                let x = number(a.url), y = number(b.url)
                if x != y { return x > y }
            }
            return a.date != b.date ? a.date > b.date : a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedDescending
        }.prefix(limit).map(\.url)
    }

    /// 140 pour « IMAG0140 » ; -1 pour un fichier qui ne vient pas de la scannette.
    nonisolated private static func number(_ url: URL) -> Int {
        guard let match = url.lastPathComponent.firstMatch(of: /^[A-Za-z_\-]*([0-9]{3,8})/) else { return -1 }
        return Int(match.1) ?? -1
    }

    /// N'écrase jamais un fichier déjà présent : « Fiche 2.pdf ».
    nonisolated static func freeURL(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
