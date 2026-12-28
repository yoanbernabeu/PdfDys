import AppKit
import PDFKit
import PdfDysCore
import SwiftUI
import XCTest
@testable import PdfDys

/// Remplit des fiches fictives et en tire les images du README et du site.
@MainActor
final class ShowcaseTests: XCTestCase {
    private var app: AppModel!, window: NSWindow!, dir: URL!
    private let suite = "PdfDysShowcase-\(ProcessInfo.processInfo.processIdentifier)"
    private var model: FicheModel { app.current! }
    private let cm: CGFloat = 72 / 2.54

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        app = AppModel(store: FicheStore(root: dir), defaults: UserDefaults(suiteName: suite)!)
        window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 1280, height: 860), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
    }

    override func tearDown() async throws {
        window.close()
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    private func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    private func open(_ url: URL) {
        app.open(file: url)
        window.contentView = NSHostingView(rootView: RootView(app: app))
        window.makeKeyAndOrderFront(nil)
        pump(0.6)
    }

    private func attach(_ data: Data, _ name: String) {
        let a = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func png(_ image: CGImage) -> Data { NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])! }

    private func shoot(_ name: String) {
        pump(0.6)
        let view = window.contentView!, rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        attach(rep.representation(using: .png, properties: [:])!, name)
    }

    private func write(_ text: String, _ x: CGFloat, _ baseline: CGFloat, _ ink: Ink = .blue) {
        model.choose(.write)
        model.select(nil)
        model.setInk(ink)
        model.startText(page: 0, x: x, baseline: baseline)
        pump(0.1)
        (window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        pump(0.1)
        XCTAssertEqual(model.items.last?.text, text)
    }

    /// Page A4 : textes imprimés (x, y depuis le haut, taille, gras).
    private func sheet(_ name: String, _ texts: [(String, CGFloat, CGFloat, CGFloat, Bool)]) throws -> URL {
        let url = dir.appendingPathComponent(name + ".pdf")
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let c = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        c.beginPDFPage(nil)
        for (text, x, y, size, bold) in texts {
            c.textPosition = CGPoint(x: x, y: 842 - y)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont(name: bold ? "Helvetica-Bold" : "Helvetica", size: size)!])), c)
        }
        c.endPDFPage(); c.closePDF()
        return url
    }

    func testFrench() {
        open(GestureTests.sample)
        write("Léa", 118, 60); write("4e B", 456, 60)
        write("dort", 200, 182); write("finissons", 160, 212); write("prennent", 222, 242)
        for (i, pair) in [("vais", "allons"), ("vas", "allez"), ("va", "vont")].enumerated() {
            write(pair.0, 154, 328 + CGFloat(i) * 30.2); write(pair.1, 392, 328 + CGFloat(i) * 30.2)
        }
        let line = { (kind: MarkItem.Kind, a: CGFloat, b: CGFloat, y: CGFloat, w: CGFloat, ink: Ink) in
            MarkItem(page: 0, kind: kind, from: CGPoint(x: a, y: y), to: CGPoint(x: b, y: y), baseline: y, width: w, ink: ink) }
        model.add([line(.underline, 79, 122, 182, 2, .red), line(.underline, 79, 109, 212, 2, .red), line(.underline, 79, 140, 242, 2, .red)])
        shoot("v1-francais")
    }

    func testMaths() throws {
        open(try sheet("Fonctions et symétrie", [
            ("Mathématiques : fonctions et symétrie", 48, 62, 18, true),
            ("Exercice 1. Trace la courbe de f(x) = x² - 1.", 48, 100, 11.5, true),
            ("Exercice 2. Trace le symétrique", 372, 100, 11.5, true), ("du triangle par rapport à (d).", 372, 116, 11.5, true)]))
        model.place(.axes)
        model.placeMath(page: 0, x: 60, baseline: 285, snapped: nil, isOnBlank: true)
        let axes = try XCTUnwrap(model.maths.first), o = try XCTUnwrap(MathLayout(axes).axesOrigin)
        let origin = CGPoint(x: axes.frame.minX + o.x, y: axes.frame.minY + o.y)
        let curve = [(-2.3, 4.29), (-2, 3), (-1, 0), (0, -1), (1, 0), (2, 3), (2.3, 4.29)].map { CGPoint(x: origin.x + $0.0 * cm, y: origin.y - $0.1 * cm) }
        var triangle = MarkItem(page: 0, path: .polygon, points: [CGPoint(x: 382, y: 270), CGPoint(x: 446, y: 270), CGPoint(x: 382, y: 175)], width: 2, ink: .blue)
        triangle.isClosed = true
        let axis = Side(CGPoint(x: 465, y: 132), CGPoint(x: 465, y: 310))
        let image = try XCTUnwrap(Symmetry.axis(axis).image(of: triangle))
        model.add([MarkItem(page: 0, path: .curve, points: curve, width: 2.5, ink: .red), triangle, image,
                   MarkItem(page: 0, kind: .line, start: axis.a, end: axis.b, width: 2, ink: .green),
                   MarkItem(page: 0, rightAngleAt: CGPoint(x: 382, y: 270), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), width: 1.5, ink: .blue),
                   MarkItem(page: 0, rightAngleAt: CGPoint(x: 548, y: 270), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), width: 1.5, ink: .blue)])
        write("(d)", 470, 150, .green)
        model.select(nil)
        model.toggle(.geometry)
        shoot("v2-maths")
    }

    /// La même feuille, telle que la scannette la voit puis telle que l'élève la reçoit.
    func testScan() throws {
        let source = try XCTUnwrap(PDFDocument(url: GestureTests.sample)), page = PageRendering.image(page: source.page(at: 0)!, items: [], width: 2400)!
        let w = 2584, h = 3650
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(red: 0.50, green: 0.33, blue: 0.20, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        var seed: UInt64 = 7
        for i in 0..<260 { // veines du bois
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            c.setStrokeColor(CGColor(red: 0.36, green: 0.22, blue: 0.12, alpha: 0.12 + CGFloat(seed >> 60) / 60)); c.setLineWidth(CGFloat(2 + seed >> 61))
            let y = CGFloat(i) * 14.3
            c.move(to: CGPoint(x: 0, y: y)); c.addCurve(to: CGPoint(x: w, y: Int(y) + 20), control1: CGPoint(x: 800, y: y + 50), control2: CGPoint(x: 1700, y: y - 40)); c.strokePath()
        }
        c.translateBy(x: 40, y: 150); c.rotate(by: 0.022)
        c.setShadow(offset: CGSize(width: 8, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.5))
        c.draw(page, in: CGRect(x: 60, y: 0, width: 2330, height: 3297))
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.setBlendMode(.multiply); c.setFillColor(CGColor(red: 0.86, green: 0.89, blue: 0.88, alpha: 1)); c.fill(CGRect(x: 60, y: 0, width: 2330, height: 3297))
        let scan = c.makeImage()!, url = dir.appendingPathComponent("IMAG0001.JPG")
        let out = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(out, scan, [kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(out))
        let store = FicheStore(root: dir.appendingPathComponent("scan")), fiche = try store.cleanPages(of: store.importFile(at: url))
        let before = try XCTUnwrap(PDFDocument(url: fiche.originalURL)), after = try XCTUnwrap(fiche.document())
        attach(png(PageRendering.image(page: before.page(at: 0)!, items: [], width: 1200)!), "v3-scan-avant")
        attach(png(PageRendering.image(page: after.page(at: 0)!, items: [], width: 1200)!), "v4-scan-apres")
    }
}
