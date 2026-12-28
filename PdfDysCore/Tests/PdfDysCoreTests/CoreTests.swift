import AppKit
import PDFKit
import XCTest
@testable import PdfDysCore

/// Fiche fictive. Les lignes de base sont connues, on peut donc mesurer l'erreur d'alignement.
enum Sample {
    static let size = CGSize(width: 595, height: 842)
    // y depuis le haut
    static let dotted: CGFloat = 200, underscore: CGFloat = 240, plain: CGFloat = 280, rule: CGFloat = 340

    static func draw(_ ctx: CGContext) {
        func text(_ s: String, _ x: CGFloat, _ y: CGFloat) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: s, attributes: [.font: NSFont(name: "Times New Roman", size: 13)!]))
            ctx.textPosition = CGPoint(x: x, y: size.height - y)
            CTLineDraw(line, ctx)
        }
        text("Le chat ................................ sur le canapé du salon.", 60, dotted)
        text("La souris ____________________ dans la grange.", 60, underscore)
        text("Complète la phrase suivante :", 60, plain)
        ctx.setLineWidth(0.7)
        for i in 0..<4 {
            let y = size.height - rule - CGFloat(i) * 24
            ctx.strokeLineSegments(between: [CGPoint(x: 60, y: y), CGPoint(x: 530, y: y)])
        }
    }

    static func pdf(box: CGRect = CGRect(origin: .zero, size: size), _ body: (CGContext) -> Void = draw) -> PDFDocument {
        let data = NSMutableData()
        var box = box
        let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil); body(ctx); ctx.endPDFPage(); ctx.closePDF()
        return PDFDocument(data: data as Data)!
    }

    /// Scan simulé : penché, grisé et bruité.
    static func scan(degrees: CGFloat) -> CGImage {
        let k: CGFloat = 150 / 72
        let w = Int(size.width * k), h = Int(size.height * k)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 0.88, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: k, y: k)
        ctx.rotate(by: -degrees * .pi / 180) // autour du coin bas gauche
        draw(ctx)
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var rng = SystemRandomNumberGenerator()
        for i in 0..<(ctx.bytesPerRow * h) {
            p[i] = UInt8(clamping: Int(p[i]) + Int.random(in: -18...18, using: &rng))
        }
        return ctx.makeImage()!
    }
}

final class LineFinderTests: XCTestCase {
    func check(_ finder: LineFinder, x: CGFloat, y: CGFloat, expect: CGFloat, tolerance: CGFloat = 1.2,
               file: StaticString = #filePath, line: UInt = #line) {
        for offset in stride(from: CGFloat(-7), through: 7, by: 3.5) {
            guard let found = finder.baseline(near: CGPoint(x: x, y: y + offset), maxDistance: 11) else {
                XCTFail("rien trouvé, décalage \(offset)", file: file, line: line); continue
            }
            XCTAssertEqual(found, expect, accuracy: tolerance, "décalage \(offset)", file: file, line: line)
        }
    }

    func testDigitalPDF() throws {
        let finder = try XCTUnwrap(LineFinder(page: Sample.pdf().page(at: 0)!))
        check(finder, x: 112, y: Sample.dotted, expect: Sample.dotted)
        check(finder, x: 170, y: Sample.dotted, expect: Sample.dotted)
        check(finder, x: 130, y: Sample.underscore, expect: Sample.underscore, tolerance: 1.8)
        check(finder, x: 260, y: Sample.plain, expect: Sample.plain)
        check(finder, x: 200, y: Sample.rule, expect: Sample.rule - 1.5)
        check(finder, x: 200, y: Sample.rule + 24, expect: Sample.rule + 22.5)
    }

    func testEmptyAreaDoesNotMoveText() throws {
        let finder = try XCTUnwrap(LineFinder(page: Sample.pdf().page(at: 0)!))
        XCTAssertNil(finder.baseline(near: CGPoint(x: 300, y: 600), maxDistance: 11))
        XCTAssertNil(finder.baseline(near: CGPoint(x: -5, y: 9000), maxDistance: 11))
    }

    func testTiltedNoisyScan() throws {
        for degrees in [CGFloat(-1), 0, 1] {
            let rep = NSBitmapImageRep(cgImage: Sample.scan(degrees: degrees))
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            let page = try XCTUnwrap(PDFDocument(data: FicheStore.makePDF(from: png))?.page(at: 0))
            let finder = try XCTUnwrap(LineFinder(page: page))
            let a = -degrees * .pi / 180
            func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                let v = Sample.size.height - y
                return CGPoint(x: x * cos(a) - v * sin(a), y: Sample.size.height - (x * sin(a) + v * cos(a)))
            }
            for (x, y, dy) in [(CGFloat(170), Sample.dotted, CGFloat(0)), (130, Sample.underscore, 0),
                               (260, Sample.plain, 0), (200, Sample.rule, -1.5)] {
                let p = place(x, y)
                check(finder, x: p.x, y: p.y, expect: p.y + dy, tolerance: 2)
            }
        }
    }

    func testIsFastEnoughForDragging() throws {
        let finder = try XCTUnwrap(LineFinder(page: Sample.pdf().page(at: 0)!))
        let start = Date()
        for i in 0..<50 { _ = finder.baseline(near: CGPoint(x: 100 + i, y: 200), maxDistance: 11) }
        let average = Date().timeIntervalSince(start) / 50
        print("Alignement : \(Int(average * 1000)) ms")
        #if DEBUG
        XCTAssertLessThan(average, 0.2) // sans optimisation du compilateur
        #else
        XCTAssertLessThan(average, 0.016) // une image à 60 Hz
        #endif
    }
}

final class RenderingTests: XCTestCase {
    /// Centre de l'encre bleue, en points depuis le haut à gauche.
    func inkBounds(_ image: CGImage, scale: CGFloat) -> CGRect {
        let rep = NSBitmapImageRep(cgImage: image)
        var r = CGRect.null
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
            let c = rep.colorAt(x: x, y: y)!
            if c.blueComponent - c.redComponent > 0.3 { r = r.union(CGRect(x: x, y: y, width: 1, height: 1)) }
        } }
        return CGRect(x: r.minX / scale, y: r.minY / scale, width: r.width / scale, height: r.height / scale)
    }

    func testExportKeepsPositionTextAndPageCount() throws {
        let item = TextItem(page: 0, x: 120, baseline: 200, text: "dort")
        let data = try XCTUnwrap(PageRendering.flattenedPDF(document: Sample.pdf(), items: [item]))
        let out = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(out.pageCount, 1)
        XCTAssertTrue(out.string!.contains("dort"))
        XCTAssertTrue(out.string!.contains("Le chat"))
        let ink = inkBounds(PageRendering.image(page: out.page(at: 0)!, items: [], width: 1190)!, scale: 2)
        XCTAssertEqual(ink.minX, 120, accuracy: 2)
        XCTAssertEqual(ink.maxY, 200, accuracy: 1) // posé sur la ligne de base
    }

    func testRotatedPageWithOffsetBox() throws {
        let doc = Sample.pdf(box: CGRect(x: 50, y: 30, width: 400, height: 600)) { ctx in
            ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 60, y: 40, width: 20, height: 20)) // coin bas gauche
        }
        let page = doc.page(at: 0)!
        page.rotation = 90
        XCTAssertEqual(page.displaySize, CGSize(width: 600, height: 400))
        let out = PDFDocument(data: PageRendering.flattenedPDF(document: doc, items: [])!)!
        let ink = inkBounds(PageRendering.image(page: out.page(at: 0)!, items: [], width: 1200)!, scale: 2)
        // Après un quart de tour horaire, le coin bas gauche passe en haut à gauche.
        XCTAssertEqual(ink.midX, 20, accuracy: 1)
        XCTAssertEqual(ink.midY, 20, accuracy: 1)
    }

    func testLongTextStaysInsidePage() {
        let item = TextItem(page: 0, x: 400, baseline: 100, text: String(repeating: "bonjour ", count: 20))
        XCTAssertLessThanOrEqual(item.frame(pageWidth: 595).maxX, 595)
    }
}

final class MarkTests: XCTestCase {
    func make(_ kind: MarkItem.Kind, _ a: CGPoint, _ b: CGPoint, baseline: CGFloat? = nil) -> MarkItem {
        MarkItem(page: 0, kind: kind, from: a, to: b, baseline: baseline, width: 2, ink: .red)
    }

    func testShakyGesturesBecomeStraight() {
        let band = make(.highlight, CGPoint(x: 200, y: 100), CGPoint(x: 80, y: 109), baseline: 104)
        XCTAssertEqual([band.start, band.end], [CGPoint(x: 80, y: 100), CGPoint(x: 200, y: 100)])
        XCTAssertEqual(make(.arrow, .zero, CGPoint(x: 100, y: 4)).end.y, 0)
        XCTAssertEqual(make(.arrow, .zero, CGPoint(x: 100, y: 40)).end.y, 40)
        // Un glissement à plat sur un mot l'entoure entièrement.
        let oval = make(.ellipse, CGPoint(x: 100, y: 200), CGPoint(x: 150, y: 203), baseline: 204)
        XCTAssertTrue(oval.box.contains(CGRect(x: 100, y: 193, width: 50, height: 13)))
    }

    func testHits() {
        let oval = make(.ellipse, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 60))
        XCTAssertTrue(oval.isHit(by: CGPoint(x: 50, y: 1), tolerance: 5))
        XCTAssertFalse(oval.isHit(by: CGPoint(x: 50, y: 30), tolerance: 5)) // on peut écrire dedans
        XCTAssertTrue(make(.link, .zero, CGPoint(x: 100, y: 100)).isHit(by: CGPoint(x: 52, y: 49), tolerance: 5))
    }

    func testExportDrawsEveryMarkAndKeepsPrintedTextBlack() throws {
        let doc = Sample.pdf { ctx in
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 100, y: 842 - 110, width: 20, height: 20)) // y 90...110
        }
        let band = MarkItem(page: 0, kind: .highlight, start: CGPoint(x: 90, y: 100), end: CGPoint(x: 200, y: 100), width: 16, ink: .black)
        var marks = [band]
        for (i, kind) in [MarkItem.Kind.ellipse, .underline, .arrow, .link].enumerated() {
            let y = 200 + CGFloat(i) * 60
            marks.append(MarkItem(page: 0, kind: kind, start: CGPoint(x: 100, y: y),
                                  end: CGPoint(x: 200, y: kind == .ellipse ? y + 30 : y), width: 3, ink: .red))
        }
        let out = PDFDocument(data: try XCTUnwrap(PageRendering.flattenedPDF(document: doc, items: [], marks: marks)))!
        let rep = NSBitmapImageRep(cgImage: PageRendering.image(page: out.page(at: 0)!, items: [], width: 1190)!)
        func color(_ x: Int, _ y: Int) -> NSColor { rep.colorAt(x: x * 2, y: y * 2)! }
        XCTAssertLessThan(color(110, 100).brightnessComponent, 0.1)
        XCTAssertLessThan(color(150, 100).blueComponent, 0.6) // jaune
        XCTAssertGreaterThan(color(150, 100).redComponent, 0.9)
        for y in [200, 260, 320, 380] { XCTAssertLessThan(color(150, y).greenComponent, 0.5, "y \(y)") }
    }

    func testOldFichesWithoutMarksStillOpen() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let json = #"{"version":1,"title":"a","sourceHash":"b","modified":"2026-12-28T10:00:00Z","items":[],"ink":"blue","size":14}"#
        XCTAssertEqual(try decoder.decode(FicheContent.self, from: Data(json.utf8)).marks, [])
    }
}

final class MathTests: XCTestCase {
    func editor(_ kind: MathItem.Kind) -> MathEditor { MathEditor(MathItem(page: 0, kind: kind, x: 50, baseline: 100))! }

    func testTypingASlashMakesAFraction() {
        var e = editor(.expression)
        e.insert("1"); e.next(); e.insert("2"); e.next(); e.insert("+3/4=(x+1)/5")
        XCTAssertEqual(e.item.parts, [
            MathPart(.text, ""), MathPart(.fraction, "1", "2"), MathPart(.text, "+"), MathPart(.fraction, "3", "4=(x+1)/5"), MathPart(.text, ""),
        ]) // dans une fraction, « / » reste un caractère : on sort avec Tab
        e = editor(.expression)
        e.insert("1"); e.next(); e.insert("2"); e.next(); e.insert("+(x+1)/"); e.insert("5"); e.next(); e.insertPart(.power); e.insert("2")
        XCTAssertEqual(e.item.parts.map(\.kind), [.text, .fraction, .text, .fraction, .text, .power, .text])
        XCTAssertEqual(e.item.parts[3].values, ["x+1", "5"])
    }

    func testDeletingAnEmptyFraction() {
        var e = editor(.expression)
        e.deleteBackward()
        XCTAssertEqual(e.item.parts, [MathPart(.text, "")])
        XCTAssertTrue(e.item.isBlank)
        e.insert("7*8"); XCTAssertEqual(e.item.parts[0].values, ["7×8"])
    }

    func testAdditionAlignsCommasAndFillsFromRight() throws {
        var e = editor(.addition)
        e.insert("12.5"); e.next(); e.insert("3,75a")
        XCTAssertEqual(e.item.numbers, ["12,5", "3,75"])
        XCTAssertEqual(MathLayout.digits("12,5", alignedOnComma: true).map(\.rank), [1, 0, -1])
        e.next()
        XCTAssertEqual(e.cell, .cell(MathItem.resultRow, -2)) // la colonne de droite d'abord
        e.insert("526")
        XCTAssertEqual(e.item[.cell(99, -2)] + e.item[.cell(99, -1)] + e.item[.cell(99, 0)], "526")
        e.go(to: .cell(MathItem.carryRow, 1)); e.insert("1")
        XCTAssertEqual(e.cell, .cell(99, 1)) // après une retenue, retour au résultat
        // Les unités des deux nombres sont l'une sous l'autre, et la case du résultat aussi.
        let cells = MathLayout(e.item).cells
        let a = try XCTUnwrap(cells.first { $0.id == .number(0) }), b = try XCTUnwrap(cells.first { $0.id == .number(1) })
        XCTAssertEqual(a.carets[1], b.carets[0], accuracy: 0.01)
        e.deleteBackward(); XCTAssertEqual(e.cell, .cell(99, 0)); XCTAssertEqual(e.item[.cell(99, 0)], "")
    }

    func testMultiplicationHasPartialRowsAndDivisionGrows() {
        var e = editor(.multiplication)
        e.insert("24"); e.next(); e.insert("13")
        let rows = Set(MathLayout(e.item).cells.compactMap { c -> Int? in if case let .cell(r, _) = c.id { r } else { nil } })
        XCTAssertEqual(rows, [0, 1, 2, 99])
        var d = editor(.division)
        d.insert("145"); d.next(); d.insert("5"); d.next(); d.insert("29")
        d.go(to: .cell(4, 1)); d.insert("45")
        XCTAssertEqual(d.item[.cell(4, 2)], "5")
        XCTAssertTrue(MathLayout(d.item).cells.contains { $0.id == .cell(5, 0) })
    }

    func testEveryKindLaysOutAndExports() throws {
        var maths: [MathItem] = []
        for (i, kind) in MathItem.Kind.allCases.enumerated() {
            var item = MathItem(page: 0, kind: kind, x: 60, baseline: 80 + CGFloat(i) * 80, size: 10, ink: .red)
            if kind == .expression { item.parts[1].values = ["1", "2"] }
            for option in item.options { item.apply(option) }
            XCTAssertGreaterThan(item.frame.width, 5, kind.rawValue)
            XCTAssertLessThan(item.frame.width, 560, kind.rawValue)
            maths.append(item)
        }
        let blank = PageRendering.flattenedPDF(document: Sample.pdf { _ in }, items: [])!
        let full = try XCTUnwrap(PageRendering.flattenedPDF(document: Sample.pdf { _ in }, items: [], maths: maths))
        XCTAssertGreaterThan(full.count, blank.count)
        XCTAssertEqual(try JSONDecoder().decode([MathItem].self, from: JSONEncoder().encode(maths)), maths)
    }

    func testGeometryMeasuresLikeARuler() throws {
        let cm: CGFloat = 72 / 2.54
        func mark(_ kind: MarkItem.Kind, _ x: CGFloat, _ y: CGFloat) -> MarkItem {
            MarkItem(page: 0, kind: kind, from: .zero, to: CGPoint(x: x, y: y), baseline: nil, width: 2, ink: .blue)
        }
        XCTAssertEqual(mark(.segment, 5.03 * cm, 0).measure, "5 cm")
        XCTAssertEqual(mark(.segment, 5.03 * cm, 0).end.x, 5 * cm, accuracy: 0.01)
        XCTAssertEqual(mark(.circle, 0, 3.24 * cm).measure, "Rayon : 3,2 cm")
        var angle = mark(.angle, 4 * cm, 0)
        XCTAssertEqual(angle.measure, "45°")
        angle.moveHandle(2, to: CGPoint(x: 1, y: -100))
        XCTAssertEqual(angle.measure, "89°")
        angle.moveHandle(1, to: CGPoint(x: 0, y: 3 * cm))
        XCTAssertEqual(angle.measure, "89°")
        XCTAssertEqual(mark(.point, 9, 9).start, .zero)

        let axes = MathItem(page: 0, kind: .axes, x: 100, baseline: 400)
        let o = try XCTUnwrap(MathLayout(axes).axesOrigin)
        let origin = CGPoint(x: axes.frame.minX + o.x, y: axes.frame.minY + o.y)
        let p = try XCTUnwrap(axes.gridPoint(near: CGPoint(x: origin.x + 2 * cm + 3, y: origin.y - cm - 2), distance: 5))
        XCTAssertEqual(p.x, origin.x + 2 * cm, accuracy: 0.01)
        XCTAssertEqual(p.y, origin.y - cm, accuracy: 0.01)
    }

    func testTextHeightFollowsThePrintedSize() throws {
        let doc = Sample.pdf { ctx in
            for (size, y) in [(CGFloat(12), CGFloat(100)), (24, 200)] {
                ctx.textPosition = CGPoint(x: 60, y: 842 - y)
                CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
                    string: "Titre de la fiche", attributes: [.font: NSFont(name: "Arial", size: size)!])), ctx)
            }
        }
        let finder = try XCTUnwrap(LineFinder(page: doc.page(at: 0)!))
        XCTAssertEqual(try XCTUnwrap(finder.textHeight(baseline: 100, from: 60, to: 130)), 8.7, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(finder.textHeight(baseline: 200, from: 60, to: 200)), 17.3, accuracy: 1)
        XCTAssertNil(finder.textHeight(baseline: 400, from: 60, to: 200))
    }
}

/// Part de pixels non blancs : une page vide donne 0.
func inkShare(_ page: PDFPage) -> Double {
    let image = PageRendering.image(page: page, items: [], width: 300)!, w = image.width, h = image.height
    var pixels = [UInt8](repeating: 255, count: w * h)
    pixels.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGImageAlphaInfo.none.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return Double(pixels.filter { $0 < 235 }.count) / Double(pixels.count)
}

final class ScannerTests: XCTestCase {
    /// Feuille posée sur une table sombre, visible à droite et en bas ; à gauche le texte touche le bord du scan.
    func testCutsTheTableButNeverTheText() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let w = 2584, h = 3600 // 300 ppp
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(red: 0.35, green: 0.22, blue: 0.12, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.saveGState()
        c.translateBy(x: -60, y: 170); c.rotate(by: 0.012)
        c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 2430, height: 3600))
        c.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for i in 0..<28 { c.fill(CGRect(x: 110, y: 200 + i * 110, width: 1900, height: 26)) } // commence à 50 px du bord du scan
        c.restoreGState()
        let url = dir.appendingPathComponent("IMAG0001.JPG")
        let out = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(out, c.makeImage()!, [kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300] as CFDictionary)
        CGImageDestinationFinalize(out)

        let store = FicheStore(root: dir.appendingPathComponent("fiches"))
        let raw = try store.importFile(at: url), fiche = try store.cleanPages(of: raw)
        XCTAssertNotNil(fiche.pages[0].cleaned)
        XCTAssertEqual(store.all().first?.pages, fiche.pages)
        let document = try XCTUnwrap(fiche.document()), page = document.page(at: 0)!
        XCTAssertLessThan(page.displaySize.width, 600)
        let image = PageRendering.image(page: page, items: [], width: 600)!, ih = image.height
        var px = [UInt8](repeating: 0, count: 600 * ih)
        px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: 600, height: ih, bitsPerComponent: 8, bytesPerRow: 600, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            .draw(image, in: CGRect(x: 0, y: 0, width: 600, height: ih)) }
        // Plus de table à droite ni en bas.
        XCTAssertFalse((0..<ih).contains { px[$0 * 600 + 596] < 200 })
        XCTAssertFalse((0..<600).contains { px[(ih - 4) * 600 + $0] < 200 })
        // Les 28 lignes sont là, dès le bord gauche.
        let column = (0..<ih).map { px[$0 * 600 + 24] < 128 }
        XCTAssertEqual(zip(column, column.dropFirst()).filter { !$0 && $1 }.count, 28)
        // Une fiche déjà commencée n'est jamais recadrée.
        var started = raw; started.content.marks = [MarkItem(page: 0, kind: .segment, from: .zero, to: CGPoint(x: 50, y: 50), baseline: nil, width: 2, ink: .blue)]
        XCTAssertEqual(try store.cleanPages(of: started), started)
        // Une fiche sans table autour garde son format.
        let plain = Sample.pdf(), same = try XCTUnwrap(PDFDocument(data: XCTUnwrap(PageCleaner.clean(plain.page(at: 0)!))))
        XCTAssertEqual(same.page(at: 0)!.displaySize.width, 595, accuracy: 1)
    }
}

final class BurstTests: XCTestCase {
    /// Même feuille, un peu décalée et bruitée, devant un décor fixe.
    private func shot(_ page: CGImage, dx: CGFloat, dy: CGFloat, finger: Bool = false) -> CGImage {
        let w = 900, h = 1200
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(gray: 0.3, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(page, in: CGRect(x: 80 + dx, y: 60 + dy, width: 740, height: 1047))
        if finger { c.setFillColor(CGColor(red: 0.8, green: 0.5, blue: 0.4, alpha: 1)); c.fill(CGRect(x: 500, y: 300, width: 90, height: 90)) }
        let p = c.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(w * h * 4) { p[i] = UInt8(max(0, min(255, Int(p[i]) * 4 / 5 + Int.random(in: -22...22)))) }
        return c.makeImage()!
    }

    private func grays(_ image: CGImage, _ rect: CGRect) -> [Double] {
        let part = image.cropping(to: rect)!, w = part.width, h = part.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                .draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return pixels.map(Double.init)
    }

    private func noise(_ image: CGImage, _ rect: CGRect) -> Double {
        let v = grays(image, rect), mean = v.reduce(0, +) / Double(v.count)
        return (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count)).squareRoot()
    }

    func testBurstIsAlignedAndCleaner() throws {
        let document = Sample.pdf(), page = PageRendering.image(page: document.page(at: 0)!, items: [], width: 1500)!
        let moves: [(CGFloat, CGFloat)] = [(0, 0), (5.3, -3.6), (-4.4, 6.2), (7.5, 2.5), (-6.7, -5.1), (2.2, 7.8)]
        let frames = moves.enumerated().map { shot(page, dx: $1.0, dy: $1.1, finger: $0 == 3) }
        let merged = try XCTUnwrap(FrameMerger.merge(frames))
        XCTAssertGreaterThanOrEqual(merged.count, 5)
        XCTAssertEqual(merged.image.width, 1800)
        // Papier nu : bien moins de grain.
        let single = noise(frames[0], CGRect(x: 200, y: 900, width: 200, height: 100))
        XCTAssertLessThan(noise(merged.image, CGRect(x: 400, y: 1800, width: 400, height: 200)), single * 0.55)
        // Bien superposé : proche de la même feuille sans bruit ni décalage, lettres comprises.
        let twice = CGContext(data: nil, width: 1800, height: 2400, bitsPerComponent: 8, bytesPerRow: 7200, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        twice.interpolationQuality = .high
        func error(_ image: CGImage) -> Double {
            twice.draw(image, in: CGRect(x: 0, y: 0, width: 1800, height: 2400))
            let text = CGRect(x: 280, y: 780, width: 1100, height: 330), a = grays(twice.makeImage()!, text)
            twice.setFillColor(CGColor(gray: 1, alpha: 1))
            twice.draw(page, in: CGRect(x: 160, y: 120, width: 1480, height: 2094))
            let b = grays(twice.makeImage()!, text).map { $0 * 0.8 }
            return zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(a.count)
        }
        XCTAssertLessThan(error(merged.image), error(frames[0]) * 0.7)
        // Le doigt n'apparaît que sur une image : il ne laisse pas de trace.
        let spot = grays(merged.image, CGRect(x: 1020, y: 1640, width: 100, height: 100))
        XCTAssertEqual(spot.reduce(0, +) / Double(spot.count), 204, accuracy: 6)
        XCTAssertNil(FrameMerger.merge([frames[0]]))
        XCTAssertNotNil(PageCleaner.clean(burst: [frames[0]]))
    }
}

final class GeometryTests: XCTestCase {
    private let cm: CGFloat = 72 / 2.54

    func testCurveIsExactForLinesAndParabolas() {
        // y = x²/50, cliquée dans le désordre.
        var curve = MarkItem(page: 0, path: .curve, points: [], width: 2, ink: .blue)
        for x in [40, -40, 0, 20, -20] as [CGFloat] { curve.append(CGPoint(x: 200 + x, y: 300 - x * x / 50)) }
        XCTAssertEqual(curve.points?.map(\.x), [160, 180, 200, 220, 240])
        for p in curve.curvePoints() { XCTAssertEqual(p.y, 300 - pow(p.x - 200, 2) / 50, accuracy: 0.05) }
        curve.append(CGPoint(x: 200.5, y: 250)) // même abscisse : le point est remplacé
        XCTAssertEqual(curve.points?.count, 5)
        let line = MarkItem(page: 0, path: .curve, points: (0..<4).map { CGPoint(x: 100 + $0 * 30, y: 100 + $0 * 10) }, width: 2, ink: .blue)
        for p in line.curvePoints() { XCTAssertEqual(p.y, 100 + (p.x - 100) / 3, accuracy: 0.05) }
        XCTAssertTrue(line.isHit(by: CGPoint(x: 145, y: 115), tolerance: 3))
        XCTAssertFalse(line.isHit(by: CGPoint(x: 145, y: 135), tolerance: 3))
    }

    func testSymmetries() throws {
        let axis = Symmetry.axis(Side(CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 50))), oblique = Symmetry.axis(Side(.zero, CGPoint(x: 10, y: 10)))
        XCTAssertEqual(axis.image(of: CGPoint(x: 70, y: 33)), CGPoint(x: 130, y: 33))
        XCTAssertEqual(oblique.image(of: CGPoint(x: 50, y: 10)).x, 10, accuracy: 0.001)
        XCTAssertEqual(Symmetry.center(CGPoint(x: 100, y: 100)).image(of: CGPoint(x: 70, y: 90)), CGPoint(x: 130, y: 110))
        var triangle = MarkItem(page: 0, path: .polygon, points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 10), CGPoint(x: 10, y: 40)], width: 2, ink: .red)
        triangle.isClosed = true
        let image = try XCTUnwrap(axis.image(of: triangle))
        XCTAssertNotEqual(image.id, triangle.id)
        XCTAssertEqual(image.points?[1].x, 140)
        XCTAssertEqual(image.edges.map(\.length), triangle.edges.map(\.length))
        let angle = MarkItem(page: 0, kind: .angle, from: CGPoint(x: 50, y: 50), to: CGPoint(x: 90, y: 50), baseline: nil, width: 2, ink: .red)
        XCTAssertEqual(axis.image(of: angle)?.measure, "45°")
        let frame = MarkItem(page: 0, kind: .rectangle, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 60, y: 40), baseline: nil, width: 2, ink: .red)
        XCTAssertEqual(axis.image(of: frame)?.kind, .rectangle)
        XCTAssertEqual(oblique.image(of: frame)?.kind, .polygon)
        XCTAssertNil(axis.image(of: MarkItem(page: 0, solid: .cube, from: .zero, to: CGPoint(x: 90, y: 90), width: 2, ink: .red)))
    }

    func testSolids() throws {
        let cube = MarkItem(page: 0, solid: .cube, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100 + 4.1 * cm, y: 130), width: 2, ink: .blue)
        XCTAssertEqual(cube.measure, "Arête : 3 cm")
        XCTAssertEqual(cube.box.width, cube.box.height, accuracy: 0.01)
        for (i, solid) in Solid.allCases.enumerated() {
            let mark = MarkItem(page: 0, solid: solid, from: CGPoint(x: 50, y: 50 + i * 90), to: CGPoint(x: 140, y: 130 + i * 90), width: 2, ink: .blue)
            let paths = solid.paths(in: mark.box)
            XCTAssertTrue(mark.box.insetBy(dx: -0.5, dy: -0.5).contains(paths.visible.boundingBox.union(paths.hidden.boundingBox)), solid.rawValue)
            let again = try JSONDecoder().decode(MarkItem.self, from: JSONEncoder().encode(mark))
            XCTAssertEqual(again, mark)
        }
    }

    func testFollowsAPrintedLine() throws {
        // Un trait oblique imprimé ; le geste passe 4 points à côté.
        let a = CGPoint(x: 100, y: 300), b = CGPoint(x: 300, y: 380)
        for dashed in [false, true] {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
            c.beginPDFPage(nil)
            if dashed { c.setLineDash(phase: 0, lengths: [6, 4]) }
            c.strokeLineSegments(between: [CGPoint(x: a.x, y: 842 - a.y), CGPoint(x: b.x, y: 842 - b.y)])
            c.endPDFPage(); c.closePDF()
            let document = PDFDocument(data: data as Data)!, finder = try XCTUnwrap(LineFinder(page: document.page(at: 0)!))
            let found = finder.printedLine(along: Side(CGPoint(x: 110, y: 308), CGPoint(x: 288, y: 372)))
            let angle = atan2(found.unit.dy, found.unit.dx) * 180 / .pi
            XCTAssertEqual(angle, atan2(80, 200) * 180 / .pi, accuracy: 0.4, "\(dashed)")
            XCTAssertEqual(Side(a, b).distance(to: found.middle), 0, accuracy: 0.6)
            let alone = Side(CGPoint(x: 100, y: 600), CGPoint(x: 300, y: 600))
            XCTAssertEqual(finder.printedLine(along: alone), alone)
        }
    }
}

final class PaperTests: XCTestCase {
    var dir: URL!
    var store: FicheStore { FicheStore(root: dir.appendingPathComponent("Fiches")) }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testWritingSnapsToSheetLines() throws {
        let mm: CGFloat = 72 / 25.4
        let seyes = try XCTUnwrap(PDFDocument(data: SheetKind.seyes.pdf())), a = try XCTUnwrap(LineFinder(page: seyes.page(at: 0)!))
        // Troisième ligne d'écriture : 32 + 2 × 8 mm. Les interlignes ne doivent pas attirer le texte.
        for offset in [CGFloat(-7), -3, 0, 3, 7] {
            XCTAssertEqual(try XCTUnwrap(a.baseline(near: CGPoint(x: 200, y: 48 * mm + offset), maxDistance: 11)), 48 * mm - 1.4, accuracy: 1.2, "\(offset)")
        }
        let grid = try XCTUnwrap(PDFDocument(data: SheetKind.grid.pdf())), b = try XCTUnwrap(LineFinder(page: grid.page(at: 0)!))
        XCTAssertEqual(try XCTUnwrap(b.baseline(near: CGPoint(x: 200, y: 50 * mm + 2), maxDistance: 11)), 50 * mm - 1.4, accuracy: 1.2)
    }

    func testPagesCanBeAddedRotatedAndMerged() throws {
        var fiche = try store.newSheet(.seyes, title: "Dictée")
        fiche.content.extraPages = [.grid, .blank]
        fiche.content.rotations = [1: 1]
        fiche.content.subject = "Français"
        try store.save(fiche)
        let again = try XCTUnwrap(store.all().first)
        XCTAssertEqual(again.content, { var c = fiche.content; c.modified = again.content.modified; return c }())
        let doc = try XCTUnwrap(again.document())
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertGreaterThan(inkShare(doc.page(at: 0)!), 0.02)
        XCTAssertGreaterThan(inkShare(doc.page(at: 1)!), 0.02)
        XCTAssertEqual(inkShare(doc.page(at: 2)!), 0)
        XCTAssertGreaterThan(doc.page(at: 1)!.displaySize.width, doc.page(at: 1)!.displaySize.height)
        XCTAssertEqual(PDFDocument(url: again.originalURL)?.pageCount, 1)

        let png = NSBitmapImageRep(cgImage: Sample.scan(degrees: 0)).representation(using: .png, properties: [:])!
        let urls = try (1...3).map { i -> URL in
            let url = dir.appendingPathComponent("photo \(i).png")
            try (png + Data([UInt8(i)])).write(to: url)
            return url
        }
        let merged = try store.importFiles(at: urls)
        let mergedDocument = try XCTUnwrap(merged.document())
        XCTAssertEqual(mergedDocument.pageCount, 3)
        for i in 0..<3 { XCTAssertGreaterThan(inkShare(mergedDocument.page(at: i)!), 0.005) }
        XCTAssertEqual(try store.importFiles(at: urls).url, merged.url)
    }

    /// Un scan de 300 ppp garde sa taille en centimètres ; une photo à 72 ppp est ramenée à l'A4.
    func testScannerKeepsPaperSize() throws {
        func jpeg(_ w: Int, _ h: Int, dpi: Double) throws -> CGSize {
            let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            let data = NSMutableData(), out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
            CGImageDestinationAddImage(out, c.makeImage()!, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
            CGImageDestinationFinalize(out)
            let document = try XCTUnwrap(PDFDocument(data: FicheStore.makePDF(from: data as Data)))
            return withExtendedLifetime(document) { document.page(at: 0)!.displaySize }
        }
        let a5 = try jpeg(1748, 2480, dpi: 300)
        XCTAssertEqual(a5.width, 419.5, accuracy: 1); XCTAssertEqual(a5.height, 595.2, accuracy: 1)
        XCTAssertEqual(try jpeg(4960, 7016, dpi: 600).height, 842, accuracy: 1)
        XCTAssertEqual(try jpeg(3024, 4032, dpi: 72).height, 842, accuracy: 1)
    }

    func testMultipageTIFF() throws {
        let data = NSMutableData()
        let out = CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 3, nil)!
        for _ in 0..<3 { CGImageDestinationAddImage(out, Sample.scan(degrees: 0), nil) }
        XCTAssertTrue(CGImageDestinationFinalize(out))
        let document = try XCTUnwrap(PDFDocument(data: try FicheStore.makePDF(from: data as Data)))
        XCTAssertEqual(document.pageCount, 3)
        for i in 0..<3 { XCTAssertGreaterThan(inkShare(document.page(at: i)!), 0.005) }
    }

    func testCleaningStraightensAndWhitensAScan() throws {
        let png = NSBitmapImageRep(cgImage: Sample.scan(degrees: 2)).representation(using: .png, properties: [:])!
        let page = try XCTUnwrap(PDFDocument(data: FicheStore.makePDF(from: png))), original = inkShare(page.page(at: 0)!), before = PageRendering.image(page: page.page(at: 0)!, items: [], width: 800)!
        XCTAssertEqual(abs(PageCleaner.tilt(of: before)) * 180 / .pi, 2, accuracy: 0.4)
        let cleaned = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(PageCleaner.clean(page.page(at: 0)!))))
        XCTAssertGreaterThan(original, 0.005)
        XCTAssertGreaterThan(inkShare(cleaned.page(at: 0)!), 0.005) // l'écriture est toujours là
        let after = PageRendering.image(page: cleaned.page(at: 0)!, items: [], width: 800)!
        XCTAssertEqual(PageCleaner.tilt(of: after) * 180 / .pi, 0, accuracy: 0.3)
        let rep = NSBitmapImageRep(cgImage: after)
        XCTAssertGreaterThan(rep.colorAt(x: 400, y: 900)!.usingColorSpace(.deviceGray)!.whiteComponent, 0.96)
    }

    func testNewMarks() throws {
        let shaky = (0...50).map { CGPoint(x: 100 + CGFloat($0) * 2, y: 300 + ($0 % 2 == 0 ? 2 : -2)) }
        let pen = MarkItem(page: 0, pen: shaky, width: 2, ink: .red)
        XCTAssertLessThan(pen.points!.dropFirst(3).dropLast(3).map { abs($0.y - 300) }.max()!, 1)
        XCTAssertTrue(pen.isHit(by: CGPoint(x: 150, y: 301), tolerance: 4))
        let box = MarkItem(page: 0, kind: .rectangle, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 200 - 142, y: 200 - 57), baseline: nil, width: 2, ink: .blue)
        XCTAssertEqual(box.measure, "5 cm sur 2 cm")
        XCTAssertEqual(box.box.maxX, 200, accuracy: 0.01)
        XCTAssertFalse(box.isHit(by: CGPoint(x: box.box.midX, y: box.box.midY), tolerance: 5))
        let png = NSBitmapImageRep(cgImage: Sample.scan(degrees: 0)).representation(using: .png, properties: [:])!
        var image = MarkItem(page: 0, image: png, frame: CGRect(x: 100, y: 400, width: 100, height: 140))
        image.moveHandle(1, to: CGPoint(x: 150, y: 0))
        XCTAssertEqual(image.box.size, CGSize(width: 50, height: 70))
        let out = PDFDocument(data: PageRendering.flattenedPDF(document: Sample.pdf { _ in }, items: [], marks: [pen, box, image])!)!
        let rep = NSBitmapImageRep(cgImage: PageRendering.image(page: out.page(at: 0)!, items: [], width: 595)!)
        XCTAssertLessThan(rep.colorAt(x: 150, y: 300)!.greenComponent, 0.6)
        XCTAssertLessThan(rep.colorAt(x: 125, y: 465)!.brightnessComponent, 0.95)
    }

    func testTimeline() {
        var line = MathItem(page: 0, kind: .numberLine, x: 0, baseline: 0)
        for _ in 0..<5 { line.apply(.step) }
        XCTAssertEqual(line.step, 100)
        var axes = MathItem(page: 0, kind: .axes, x: 0, baseline: 0)
        let full = axes.frame.width
        axes.apply(.quadrant)
        XCTAssertLessThan(axes.frame.width, full * 0.7)
        XCTAssertNotNil(axes.gridPoint(near: CGPoint(x: axes.frame.midX, y: axes.frame.midY), distance: 40))
    }
}

final class ProfileTests: XCTestCase {
    let lea = Profile(firstName: " Léa ", lastName: "Martin", className: "4e B")

    func testFileName() {
        XCTAssertEqual(lea.fileName(title: "Le présent"), "Martin Léa - 4e B - Le présent.pdf")
        XCTAssertEqual(Profile(className: "4e/B").fileName(title: "a:b"), "4e-B - a-b.pdf")
        XCTAssertEqual(Profile().fileName(title: "Fiche"), "Fiche - complété.pdf")
    }

    func testLabels() {
        XCTAssertEqual(Profile.Field(label: "NOM : "), .lastName)
        XCTAssertEqual(Profile.Field(label: "Prénom : ....."), .firstName)
        XCTAssertEqual(Profile.Field(label: "Nom et prénom :"), .fullName)
        XCTAssertEqual(Profile.Field(label: "Prénom : ......  Classe : ..."), .className)
        let known: [(String, Profile.Field)] = [
            ("Élève :", .fullName), ("Nom de l'élève :", .fullName), ("Prénom de l’élève : ", .firstName),
            ("Nom de famille : ....", .lastName), ("Prénoms :", .firstName), ("Cl. : ", .className), ("Cl :", .className),
            ("Date : ...", .date), ("Classe : 4e B   Date :", .date),
            ("Nom", .lastName), (" Classe ", .className), ("Nom Classe", .className), ("Nom Prénom", .fullName),
        ]
        for (text, field) in known { XCTAssertEqual(Profile.Field(label: text), field, text) }
        for text in ["Souligne le nom", "Date de naissance :", "La classe", "éclat :", "Nom du professeur :", ""] {
            XCTAssertNil(Profile.Field(label: text), text)
        }
        XCTAssertNil(Profile.Field(label: "Le pronom : "))
        XCTAssertNil(Profile.Field(label: "Le nom est un mot"))
    }

    func testSuggestionsStartWithTheLikelyValue() {
        XCTAssertEqual(lea.suggestions(for: .className), ["4e B", "Léa Martin", "Léa", "Martin"])
        XCTAssertEqual(Profile().suggestions(for: .lastName), [])
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 5, hour: 12))!
        XCTAssertEqual(lea.suggestions(for: .date, today: day), ["05/03/2026", "5 mars 2026"])
        XCTAssertEqual(lea.suggestions(for: nil, today: day).last, "05/03/2026")
    }
}

final class StoreTests: XCTestCase {
    func testImportSaveAndResume() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = dir.appendingPathComponent("Fiche français.pdf")
        try Sample.pdf().dataRepresentation()!.write(to: source)
        let store = FicheStore(root: dir.appendingPathComponent("Fiches"))

        var fiche = try store.importFile(at: source)
        XCTAssertEqual(fiche.content.title, "Fiche français")
        fiche.content.items = [TextItem(page: 0, x: 1, baseline: 2, text: "été")]
        try store.save(fiche)

        let again = try store.importFile(at: source)
        XCTAssertEqual(again.url, fiche.url)
        XCTAssertEqual(again.content.items, fiche.content.items)
        XCTAssertEqual(store.all().count, 1)

        let bad = dir.appendingPathComponent("a.txt")
        try Data("bonjour".utf8).write(to: bad)
        XCTAssertThrowsError(try store.importFile(at: bad)) { XCTAssertEqual($0 as? FicheError, .unreadable) }
    }

    func testHugeImageBecomesA4Sized() throws {
        let png = NSBitmapImageRep(cgImage: Sample.scan(degrees: 0)).representation(using: .png, properties: [:])!
        let page = PDFDocument(data: try FicheStore.makePDF(from: png))!.page(at: 0)!
        XCTAssertEqual(page.displaySize.height, 842, accuracy: 1)
    }
}
