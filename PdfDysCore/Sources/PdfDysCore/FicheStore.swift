import AppKit
import CryptoKit
import ImageIO
import PDFKit

public enum FicheError: LocalizedError, Equatable {
    case unreadable, locked

    public var errorDescription: String? {
        switch self {
        case .unreadable: "Ce fichier ne s'ouvre pas. Choisis un PDF ou une image (JPEG, PNG, HEIC, TIFF)."
        case .locked: "Ce PDF est protégé par un mot de passe. Demande une version sans mot de passe."
        }
    }
}

/// Une page de la fiche, dans l'ordre choisi par l'élève. Les fichiers eux-mêmes ne changent jamais.
public struct PageSource: Codable, Equatable, Hashable, Identifiable, Sendable {
    public static let sheetPrefix = "feuille:"

    public var id: String
    /// Fichier du paquet, ou « feuille:seyes » pour une page vierge.
    public var file: String
    public var index = 0
    /// Quarts de tour ajoutés.
    public var turns = 0
    /// Version nettoyée, affichée à la place.
    public var cleaned: String?

    public init(file: String, index: Int = 0) { (id, self.file, self.index) = ("\(file)#\(index)", file, index) }
    public init(sheet: SheetKind) {
        self.init(file: Self.sheetPrefix + sheet.rawValue)
        id = UUID().uuidString // la même feuille peut servir plusieurs fois
    }
    public var sheet: SheetKind? { file.hasPrefix(Self.sheetPrefix) ? SheetKind(rawValue: String(file.dropFirst(Self.sheetPrefix.count))) : nil }
}

/// Le contenu enregistré à côté de l'original.
public struct FicheContent: Codable, Equatable, Sendable {
    public var version = 1
    public var title: String
    public var sourceHash: String
    public var modified: Date
    public var items: [TextItem] = []
    public var marks: [MarkItem] = []
    public var maths: [MathItem] = []
    public var ink: Ink = .blue
    public var size: CGFloat = 14
    public var subject: String?
    /// `nil` tant que les pages sont celles de l'original.
    public var pages: [PageSource]?
    // Ancien format (0.6), relu puis converti en `pages`.
    public var rotations: [Int: Int] = [:]
    public var extraPages: [SheetKind] = []
    public var cleaned: [Int] = []
}

extension FicheContent {
    /// Les fiches enregistrées par une version plus ancienne n'ont pas tous les champs.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(version: try c.decode(Int.self, forKey: .version),
                  title: try c.decode(String.self, forKey: .title),
                  sourceHash: try c.decode(String.self, forKey: .sourceHash),
                  modified: try c.decode(Date.self, forKey: .modified),
                  items: try c.decode([TextItem].self, forKey: .items),
                  marks: try c.decodeIfPresent([MarkItem].self, forKey: .marks) ?? [],
                  maths: try c.decodeIfPresent([MathItem].self, forKey: .maths) ?? [],
                  ink: try c.decode(Ink.self, forKey: .ink),
                  size: try c.decode(CGFloat.self, forKey: .size),
                  subject: try c.decodeIfPresent(String.self, forKey: .subject),
                  pages: try c.decodeIfPresent([PageSource].self, forKey: .pages),
                  rotations: try c.decodeIfPresent([Int: Int].self, forKey: .rotations) ?? [:],
                  extraPages: try c.decodeIfPresent([SheetKind].self, forKey: .extraPages) ?? [],
                  cleaned: try c.decodeIfPresent([Int].self, forKey: .cleaned) ?? [])
    }
}

public struct Fiche: Identifiable, Equatable, Sendable {
    public var url: URL
    public var content: FicheContent
    public var id: URL { url }
    public var originalURL: URL { url.appendingPathComponent("original.pdf") }
    public func cleanedURL(page: Int) -> URL { url.appendingPathComponent("page-\(page + 1).pdf") }

    public var pages: [PageSource] {
        if let pages = content.pages { return pages }
        var pages = (0..<(PDFDocument(url: originalURL)?.pageCount ?? 0)).map { PageSource(file: "original.pdf", index: $0) }
        for index in content.cleaned where pages.indices.contains(index) { pages[index].cleaned = cleanedURL(page: index).lastPathComponent }
        pages += content.extraPages.map(PageSource.init(sheet:))
        for (index, turns) in content.rotations where pages.indices.contains(index) { pages[index].turns = turns }
        return pages
    }

    /// Les pages telles que l'élève les voit, dans son ordre.
    public func document() -> PDFDocument? { document(pages: pages) }

    public func document(pages: [PageSource]) -> PDFDocument? {
        guard let original = PDFDocument(url: originalURL) else { return nil }
        let plain = pages.enumerated().allSatisfy { $1.file == "original.pdf" && $1.index == $0 && $1.turns == 0 && $1.cleaned == nil }
        if plain, pages.count == original.pageCount { return original }
        // Une page copiée perd son contenu si son document d'origine est libéré avant l'écriture.
        var sources = ["original.pdf": original]
        func copy(_ file: String, _ index: Int) -> PDFPage? {
            if sources[file] == nil {
                sources[file] = file.hasPrefix(PageSource.sheetPrefix)
                    ? PageSource(file: file).sheet.flatMap { PDFDocument(data: $0.pdf()) } : PDFDocument(url: url.appendingPathComponent(file))
            }
            return sources[file]?.page(at: index)?.copy() as? PDFPage
        }
        let result = PDFDocument()
        for source in pages {
            // Un fichier manquant laisse une page blanche : les réponses des autres pages restent à leur place.
            guard let page = source.cleaned.flatMap({ copy($0, 0) }) ?? copy(source.file, source.index)
                ?? copy(PageSource(sheet: .blank).file, 0) else { return nil }
            page.rotation = (page.rotation + source.turns * 90) % 360
            result.insert(page, at: result.pageCount)
        }
        return withExtendedLifetime(sources) { result.dataRepresentation().flatMap(PDFDocument.init(data:)) }
    }
}

/// Range les fiches dans des paquets `.pdfdys` : `original.pdf` (jamais modifié) + `annotations.json`.
public struct FicheStore: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static var standard: FicheStore {
        FicheStore(root: URL.applicationSupportDirectory.appendingPathComponent("PdfDys/Fiches"))
    }

    public func all() -> [Fiche] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "pdfdys" }
            .compactMap { load(root.appendingPathComponent($0.lastPathComponent, isDirectory: true)) }
            .sorted { $0.content.modified > $1.content.modified }
    }

    private func load(_ url: URL) -> Fiche? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url.appendingPathComponent("annotations.json")),
              let content = try? decoder.decode(FicheContent.self, from: data) else { return nil }
        return Fiche(url: url, content: content)
    }

    /// Ouvre un fichier. S'il a déjà été ouvert, on reprend le travail en cours.
    /// Copie des fichiers dans la fiche et renvoie leurs pages, dans l'ordre.
    public func addPages(_ files: [Data], to fiche: Fiche) throws -> [PageSource] {
        let parts = try files.map(Self.makePDF) // tout est lisible avant d'écrire quoi que ce soit
        return try parts.flatMap { part -> [PageSource] in
            let name = "ajout-\(UUID().uuidString).pdf"
            guard let count = PDFDocument(data: part)?.pageCount else { throw FicheError.unreadable }
            try part.write(to: fiche.url.appendingPathComponent(name), options: .atomic)
            return (0..<count).map { PageSource(file: name, index: $0) }
        }
    }

    public func importFile(at source: URL) throws -> Fiche {
        try importFiles(at: [source])
    }

    /// Plusieurs fichiers choisis ensemble, des photos par exemple, forment une seule fiche.
    public func importFiles(at sources: [URL]) throws -> Fiche {
        guard let first = sources.first else { throw FicheError.unreadable }
        let files = try sources.map { source -> Data in
            guard let data = try? Data(contentsOf: source) else { throw FicheError.unreadable }
            return data
        }
        let hash = SHA256.hash(data: files.count == 1 ? files[0] : files.reduce(Data()) { $0 + SHA256.hash(data: $1) })
            .map { String(format: "%02x", $0) }.joined()
        if let existing = all().first(where: { $0.content.sourceHash == hash }) { return existing }
        let parts = try files.map(Self.makePDF)
        let pdf = parts.count == 1 ? parts[0] : try Self.merged(parts)
        return try create(pdf: pdf, title: first.deletingPathExtension().lastPathComponent, hash: hash)
    }

    /// Recadre et redresse toutes les pages d'une fiche encore vierge. L'original reste dans la fiche.
    public func cleanPages(of fiche: Fiche) throws -> Fiche {
        let content = fiche.content
        var pages = fiche.pages
        guard content.items.isEmpty, content.marks.isEmpty, content.maths.isEmpty, pages.allSatisfy({ $0.cleaned == nil }) else { return fiche }
        for (index, source) in pages.enumerated() where source.sheet == nil {
            try autoreleasepool {
                guard let document = PDFDocument(url: fiche.url.appendingPathComponent(source.file)), let page = document.page(at: source.index),
                      let data = withExtendedLifetime(document, { PageCleaner.clean(page) }) else { return }
                let name = "propre-\(UUID().uuidString).pdf"
                try data.write(to: fiche.url.appendingPathComponent(name), options: .atomic)
                pages[index].cleaned = name
            }
        }
        var result = fiche
        result.content.pages = pages
        (result.content.rotations, result.content.extraPages, result.content.cleaned) = ([:], [], [])
        try save(result)
        return result
    }

    /// Nouvelle feuille vierge.
    public func newSheet(_ kind: SheetKind, title: String) throws -> Fiche {
        try create(pdf: kind.pdf(), title: title, hash: UUID().uuidString)
    }

    private static func merged(_ parts: [Data]) throws -> Data {
        let result = PDFDocument()
        var sources: [PDFDocument] = [] // gardés en vie jusqu'à l'écriture
        for part in parts {
            guard let document = PDFDocument(data: part) else { throw FicheError.unreadable }
            sources.append(document)
            for i in 0..<document.pageCount {
                if let page = document.page(at: i)?.copy() as? PDFPage { result.insert(page, at: result.pageCount) }
            }
        }
        guard let data = withExtendedLifetime(sources, { result.dataRepresentation() }) else { throw FicheError.unreadable }
        return data
    }

    private func create(pdf: Data, title: String, hash: String) throws -> Fiche {
        let url = root.appendingPathComponent("\(UUID().uuidString).pdfdys", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let fiche = Fiche(url: url, content: FicheContent(
            title: title, sourceHash: hash, modified: .now))
        try pdf.write(to: fiche.originalURL, options: .atomic)
        try save(fiche)
        return fiche
    }

    public func save(_ fiche: Fiche) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(fiche.content)
            .write(to: fiche.url.appendingPathComponent("annotations.json"), options: .atomic)
    }

    public func trash(_ fiche: Fiche) throws {
        try FileManager.default.trashItem(at: fiche.url, resultingItemURL: nil)
    }

    // MARK: - Conversion

    public static func makePDF(from data: Data) throws -> Data {
        if let document = PDFDocument(data: data) {
            guard !document.isLocked else { throw FicheError.locked }
            guard document.pageCount > 0 else { throw FicheError.unreadable }
            return normalized(document) ?? data
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw FicheError.unreadable }
        // Un scanner peut ranger plusieurs pages dans un seul TIFF.
        let isTIFF = CGImageSourceGetType(source) as String? == "public.tiff"
        let images = (0..<(isTIFF ? CGImageSourceGetCount(source) : 1)).compactMap { index -> (image: CGImage, paper: CGSize?)? in
            // Applique l'orientation de la photo et évite les images démesurées.
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3508,
            ] as CFDictionary) else { return nil }
            return (image, paperSize(source, index, image))
        }
        guard !images.isEmpty else { throw FicheError.unreadable }
        let sizes = images.map { CGSize(width: $0.image.width, height: $0.image.height) }
        guard let pdf = pdf(pages: sizes, paper: images.map(\.paper), draw: { index, context in
            context.draw(images[index].image, in: CGRect(origin: .zero, size: sizes[index]))
        }) else { throw FicheError.unreadable }
        return pdf
    }

    /// Taille réelle de la feuille, quand un scanner a noté sa résolution : les centimètres sont alors justes.
    /// Une photo indique 72 points par pouce sans que cela veuille rien dire : on l'ignore.
    private static func paperSize(_ source: CGImageSource, _ index: Int, _ image: CGImage) -> CGSize? {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let dpi = info[kCGImagePropertyDPIWidth] as? Double, let dpiY = info[kCGImagePropertyDPIHeight] as? Double,
              (150...1300).contains(dpi), abs(dpi - dpiY) < 1,
              let w = info[kCGImagePropertyPixelWidth] as? Double, let h = info[kCGImagePropertyPixelHeight] as? Double else { return nil }
        let long = max(w, h) / dpi * 72
        guard (400...1300).contains(long) else { return nil }
        let k = long / Double(max(image.width, image.height))
        return CGSize(width: Double(image.width) * k, height: Double(image.height) * k)
    }

    /// Certains scans déclarent des pages gigantesques ou minuscules : on les ramène au format A4,
    /// sinon la taille du texte n'aurait plus de sens.
    private static func normalized(_ document: PDFDocument) -> Data? {
        let pages = (0..<document.pageCount).compactMap(document.page(at:))
        let isUnusual = pages.contains {
            let side = max($0.displaySize.width, $0.displaySize.height)
            return side > 1300 || side < 400
        }
        guard isUnusual else { return nil }
        return pdf(pages: pages.map(\.displaySize)) { pages[$0].draw(with: .cropBox, to: $1) }
    }

    private static func pdf(pages: [CGSize], paper: [CGSize?] = [], draw: (Int, CGContext) -> Void) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for (index, size) in pages.enumerated() {
            let real = paper.indices.contains(index) ? paper[index] : nil
            let scale = real.map { $0.width / size.width } ?? 842 / max(size.width, size.height)
            var box = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
            context.beginPage(mediaBox: &box)
            context.scaleBy(x: scale, y: scale)
            draw(index, context)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }
}
