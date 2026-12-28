import AppKit
import PDFKit
import PdfDysCore
import SwiftUI
import XCTest
@testable import PdfDys

/// Rejoue de vrais évènements souris et clavier dans une fenêtre.
@MainActor
final class GestureTests: XCTestCase {
    static let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Exemples/Fiche de démonstration.pdf").standardizedFileURL
    var app: AppModel!
    let suite = "PdfDysTests-\(ProcessInfo.processInfo.processIdentifier)"
    var window: NSWindow!
    var dir: URL!
    var model: FicheModel { app.current! }

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        app = AppModel(store: FicheStore(root: dir), defaults: UserDefaults(suiteName: suite)!)
        app.open(file: Self.sample)
        XCTAssertNil(app.error)
        window = NSWindow(contentRect: CGRect(x: 50, y: 50, width: 1280, height: 780),
                          styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: RootView(app: app))
        window.makeKeyAndOrderFront(nil)
        pump(0.6)
    }

    override func tearDown() async throws {
        window.close()
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    func pump(_ s: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    func views<T: NSView>(_ type: T.Type, in view: NSView? = nil) -> [T] {
        let v = view ?? window.contentView!
        return (v as? T).map { [$0] } ?? v.subviews.flatMap { views(type, in: $0) }
    }

    func location(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let page = views(PageView.self)[0]
        page.scrollToVisible(CGRect(x: x, y: y - 120, width: 1, height: 240))
        return page.convert(CGPoint(x: x, y: y), to: nil)
    }

    func mouse(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    func click(_ x: CGFloat, _ y: CGFloat, clicks: Int = 1) {
        let p = location(x, y)
        NSApp.postEvent(mouse(.leftMouseUp, p, clicks: clicks), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, p, clicks: clicks))
        while NSApp.nextEvent(matching: [.leftMouseUp], until: nil, inMode: .default, dequeue: true) != nil {}
        pump()
    }

    func type(_ s: String) throws {
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView,
                                   "premier répondeur : \(String(describing: window.firstResponder)), textes : \(model.items.count), édition : \(String(describing: model.editingID))")
        editor.insertText(s, replacementRange: editor.selectedRange())
        pump()
    }

    func snapshot(_ name: String) throws {
        pump(0.4)
        let view = window.contentView!
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let a = XCTAttachment(data: rep.representation(using: .png, properties: [:])!, uniformTypeIdentifier: "public.png")
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    func testStudentWorkflow() throws {
        try snapshot("1-vide")
        click(190, 180); try type("dort")
        XCTAssertEqual(model.items[0].baseline, 182, accuracy: 1.5)
        XCTAssertEqual(model.items[0].x, 190, accuracy: 0.5)
        click(170, 207); try type("finissons")
        XCTAssertEqual(model.items[1].baseline, 212, accuracy: 1.5)
        click(60, 472); try type("Je me lève à sept heures.")
        XCTAssertEqual(model.items[2].baseline, 478.5, accuracy: 1.5)
        click(150, 325); try type("vais")
        XCTAssertEqual(model.items[3].baseline, 328, accuracy: 1.5)
        try snapshot("2-frappe")

        // Cliquer sans écrire ne laisse rien.
        click(300, 750); XCTAssertEqual(model.items.count, 5)
        click(200, 178) // sélectionne « dort »
        XCTAssertEqual(model.items.count, 4)
        XCTAssertEqual(model.current?.text, "dort")
        XCTAssertNil(model.editingID)
        model.setInk(.red)
        try snapshot("3-selection")

        // Glisser vers la ligne b.
        _ = location(200, 178)
        let from = location(200, 178), to = location(260, 239)
        NSApp.postEvent(mouse(.leftMouseDragged, to), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, to), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, from)); pump()
        XCTAssertEqual(model.items[0].x, 250, accuracy: 1)
        XCTAssertEqual(model.items[0].baseline, 242, accuracy: 1.5)
        model.undo()
        XCTAssertEqual(model.items[0].baseline, 182, accuracy: 1.5)

        click(200, 178, clicks: 2); try type(" bien")
        XCTAssertEqual(model.items[0].text, "dort bien")

        // Fermer puis rouvrir : rien n'est perdu.
        let saved = model.items
        app.close(); pump(0.5); try snapshot("4-accueil")
        app.open(try XCTUnwrap(app.recents.first))
        XCTAssertEqual(model.items, saved)
        // Rouvrir le même fichier pendant qu'on y travaille ne perd rien non plus.
        model.setInk(.green); model.startText(page: 0, x: 60, baseline: 700); model.type("fin")
        app.open(file: Self.sample)
        XCTAssertEqual(model.items.last?.text, "fin")
    }

    /// Glisse d'un point à l'autre de la page.
    func drag(_ a: CGPoint, _ b: CGPoint) {
        _ = location(a.x, a.y)
        let from = location(a.x, a.y)
        let to = views(PageView.self)[0].convert(b, to: nil)
        NSApp.postEvent(mouse(.leftMouseDragged, to), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, to), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, from))
        pump()
    }

    func testAnnotations() throws {
        click(190, 180); try type("dort")
        model.choose(.highlight)
        XCTAssertNil(model.editingID)
        drag(CGPoint(x: 75, y: 178), CGPoint(x: 130, y: 184)) // « Le chat », geste tremblant
        XCTAssertEqual(model.marks.last!.start.y, 178, accuracy: 1.5)
        XCTAssertEqual(model.marks.last!.start.y, model.marks.last!.end.y)
        model.choose(.ellipse); drag(CGPoint(x: 335, y: 208), CGPoint(x: 375, y: 210))
        model.choose(.underline); model.setInk(.red); drag(CGPoint(x: 75, y: 246), CGPoint(x: 135, y: 249))
        XCTAssertEqual(model.marks.last!.start.y, 244.5, accuracy: 1.5)
        model.choose(.arrow); model.setInk(.green); drag(CGPoint(x: 450, y: 170), CGPoint(x: 330, y: 176))
        model.choose(.link)
        click(120, 325)
        XCTAssertEqual(model.marks.count, 4)
        click(370, 385)
        XCTAssertEqual(model.marks.map(\.kind), [.highlight, .ellipse, .underline, .arrow, .link])
        try snapshot("5-annotations")

        // « Écrire » : cliquer sur une flèche la sélectionne, la glisser la déplace.
        model.choose(.write)
        let y = model.marks[3].start.y
        click(400, y)
        XCTAssertEqual(model.currentMark?.kind, .arrow)
        try snapshot("6-fleche")
        drag(CGPoint(x: 400, y: y), CGPoint(x: 400, y: y + 40))
        XCTAssertEqual(model.marks[3].start.y, y + 40, accuracy: 1)
        // Cliquer sur un mot surligné écrit.
        click(100, 178); XCTAssertNotNil(model.editingID)

        model.choose(.eraser)
        click(100, 178); XCTAssertEqual(model.marks.count, 4)
        click(200, 178); XCTAssertTrue(model.items.isEmpty)
        model.undo(); XCTAssertEqual(model.items.count, 1)
        model.undo(); XCTAssertEqual(model.marks.count, 5)
        let saved = model.snapshot
        app.open(file: Self.sample)
        XCTAssertEqual(model.snapshot, saved)
    }

    func testGrabbingExistingMarksWithAnotherTool() throws {
        click(190, 180); try type("dort")
        model.choose(.arrow)
        drag(CGPoint(x: 330, y: 420), CGPoint(x: 450, y: 420))
        XCTAssertEqual(model.marks.count, 1)

        // Glisser une flèche existante la déplace, sans en créer une autre.
        drag(CGPoint(x: 390, y: 420), CGPoint(x: 390, y: 550))
        XCTAssertEqual(model.marks.count, 1)
        XCTAssertEqual(model.marks[0].start.y, 550, accuracy: 1)
        for tool in [Tool.link, .ellipse, .underline, .highlight, .arrow] {
            model.choose(tool)
            click(390, 550)
            XCTAssertEqual(model.marks.count, 1, tool.title)
            XCTAssertEqual(model.currentMark?.kind, .arrow, tool.title)
        }
        // Avec la flèche en main, un clic choisit le texte, puis on peut le glisser.
        click(200, 178)
        XCTAssertEqual(model.current?.text, "dort")
        drag(CGPoint(x: 200, y: 178), CGPoint(x: 230, y: 208))
        XCTAssertEqual(model.items[0].baseline, 212, accuracy: 1.5)
        XCTAssertEqual(model.marks.count, 1)

        // On peut toujours souligner un mot surligné.
        model.choose(.highlight); drag(CGPoint(x: 75, y: 238), CGPoint(x: 130, y: 238))
        model.choose(.underline); drag(CGPoint(x: 80, y: 244), CGPoint(x: 130, y: 244))
        XCTAssertEqual(model.marks.map(\.kind), [.arrow, .highlight, .underline])
        // Et relier deux points par deux clics, ou partir vers un tracé existant.
        model.choose(.link); click(120, 325); click(390, 550)
        XCTAssertEqual(model.marks.last?.kind, .link)
    }

    func testUndoRedoWhileTyping() throws {
        click(190, 180); try type("dort")
        XCTAssertFalse(model.canRedo)
        model.undo(); pump()
        XCTAssertEqual(model.items[0].text, "")
        XCTAssertTrue(model.canRedo)
        try snapshot("7-retablir")
        model.redo(); pump()
        XCTAssertEqual(model.items[0].text, "dort")
        model.endEditing(); model.undo()
        XCTAssertTrue(model.items.isEmpty)
        model.redo()
        XCTAssertEqual(model.items.first?.text, "dort")
    }

    func testProfileSuggestions() throws {
        click(120, 58)
        XCTAssertTrue(model.suggestsProfile) // profil vide : on propose de le remplir
        app.profile = Profile(firstName: "Léa", lastName: "Martin", className: "4e B")
        XCTAssertEqual(AppModel(store: FicheStore(root: dir), defaults: UserDefaults(suiteName: suite)!).profile, app.profile)
        XCTAssertEqual(model.field, .firstName)
        try snapshot("8-profil")
        model.canvas?.fill("Léa"); pump()
        XCTAssertEqual(model.items.map(\.text), ["Léa"])
        XCTAssertFalse(model.suggestsProfile)
        click(460, 58); XCTAssertEqual(model.field, .className)
        model.canvas?.fill("4e B")
        XCTAssertEqual(model.items[1].baseline, 60, accuracy: 1.5)
        click(200, 178); XCTAssertFalse(model.suggestsProfile) // milieu de fiche : rien
        model.undo(); model.undo(); model.undo()
        XCTAssertTrue(model.items.isEmpty)
    }

    /// « Imprime » dans un fichier et compare au PDF rendu.
    func testPrintedPageMatchesTheScreen() throws {
        click(190, 180); try type("dort")
        model.choose(.underline); model.setInk(.red)
        drag(CGPoint(x: 75, y: 246), CGPoint(x: 135, y: 246))
        let data = try XCTUnwrap(model.exportedPDF())
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("papier.pdf")
        let info = Printing.info()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = try XCTUnwrap(Printing.operation(pdf: data, title: "Test", info: info))
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        XCTAssertTrue(operation.run())

        let paper = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(paper.pageCount, 1)
        let page = try XCTUnwrap(paper.page(at: 0))
        XCTAssertEqual(page.displaySize.width, 595, accuracy: 2)
        XCTAssertEqual(page.displaySize.height, 842, accuracy: 2)
        func redInk(_ page: PDFPage) -> CGRect {
            let rep = NSBitmapImageRep(cgImage: PageRendering.image(page: page, items: [], width: 595)!)
            var r = CGRect.null
            for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
                let c = rep.colorAt(x: x, y: y)!
                if c.redComponent - c.blueComponent > 0.3 { r = r.union(CGRect(x: x, y: y, width: 1, height: 1)) }
            } }
            return r
        }
        let expected = redInk(try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))), printed = redInk(page)
        XCTAssertFalse(expected.isNull)
        XCTAssertEqual(printed.minX, expected.minX, accuracy: 2)
        XCTAssertEqual(printed.minY, expected.minY, accuracy: 2)
        XCTAssertEqual(printed.width, expected.width, accuracy: 2)
    }

    /// Tape au clavier, comme un élève.
    func keys(_ text: String) {
        for c in text {
            let code: UInt16 = c == "\t" ? 48 : c == "\u{7f}" ? 51 : 0
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: String(c),
                charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: code)!)
        }
        pump()
    }

    func testMaths() throws {
        model.toggleMathPanel()
        try snapshot("9-panneau")
        model.addPart(.fraction)
        click(130, 676) // 12 + 29 = ____
        XCTAssertEqual(model.maths[0].frame.maxY, 680, accuracy: 1.8) // au-dessus du trait
        keys("3\t4\t+1/2\t=")
        XCTAssertEqual(model.maths[0].parts.map(\.values), [[""], ["3", "4"], ["+"], ["1", "2"], ["="]])
        model.undo(); XCTAssertEqual(model.maths[0].parts.last?.values, [""])
        XCTAssertNotNil(model.editingMathID)
        model.redo()

        model.place(.addition); click(70, 730)
        keys("148\t75\t3")
        XCTAssertEqual(model.maths[1].numbers, ["148", "75"])
        XCTAssertEqual(model.maths[1][.cell(99, 0)], "3")
        // Cliquer dans une case de retenue, puis taper.
        let view = views(MathView.self).first { $0.item.kind == .addition }!
        let cell = MathLayout(view.item).cells.first { $0.id == .cell(0, 1) }!.rect
        click(view.frame.minX + 8 + cell.midX, view.frame.minY + 8 + cell.midY)
        keys("12")
        XCTAssertEqual(model.maths[1][.cell(0, 1)], "1")
        XCTAssertEqual(model.maths[1][.cell(99, 1)], "2")
        model.place(.multiplication); click(190, 730); keys("24\t13\t27")
        model.place(.division); click(330, 730); keys("145\t5\t29")
        XCTAssertEqual(model.maths[3].numbers, ["145", "5", "29"])
        try snapshot("A-operations")
        model.place(.table); click(60, 480); keys("2\t4\t6"); model.applyMath(.addColumn)
        XCTAssertEqual(model.maths[4].columns, 5)
        model.select(nil)

        // Symbole avant puis pendant la frappe.
        model.toggleMathPanel(); model.insertSymbol("π"); click(300, 640); try type("r"); model.insertSymbol("²")
        XCTAssertEqual(model.items.last?.text, "πr²")
        XCTAssertTrue(model.isMathPanelOpen)
        model.choose(.write)

        // Une fraction laissée vide disparaît sans laisser de trace dans l'historique.
        let before = model.snapshot
        model.place(.expression); click(500, 600); model.select(nil)
        XCTAssertEqual(model.snapshot, before)
        let saved = model.snapshot
        app.open(file: Self.sample); XCTAssertEqual(model.snapshot, saved)
        XCTAssertNotNil(model.exportedPDF())
    }

    func testGeometry() throws {
        let cm: CGFloat = 72 / 2.54
        model.place(.axes); click(300, 560)
        let axes = model.maths[0]
        let o = CGPoint(x: axes.frame.minX + MathLayout(axes).axesOrigin!.x, y: axes.frame.minY + MathLayout(axes).axesOrigin!.y)
        XCTAssertEqual(o.x, 300, accuracy: 3)
        model.choose(.point)
        click(o.x + 2 * cm + 2, o.y - 3 * cm + 2)
        XCTAssertEqual(model.marks[0].start.x, o.x + 2 * cm, accuracy: 0.1)
        XCTAssertEqual(model.marks[0].start.y, o.y - 3 * cm, accuracy: 0.1)
        model.choose(.segment)
        drag(CGPoint(x: o.x, y: o.y + 1), CGPoint(x: o.x + 4 * cm - 2, y: o.y + 1))
        XCTAssertEqual(model.marks[1].measure, "4 cm")
        model.choose(.circle); model.setInk(.red); drag(CGPoint(x: 150, y: 440), CGPoint(x: 150 + 1.5 * cm, y: 440))
        XCTAssertEqual(model.marks[2].measure, "Rayon : 1,5 cm")
        model.choose(.angle); model.setInk(.green); drag(CGPoint(x: 400, y: 440), CGPoint(x: 500, y: 440))
        XCTAssertEqual(model.measure, "45°")
        try snapshot("B-geometrie")
        // Régler le second côté avec sa poignée.
        let handle = views(HandleView.self).first { $0.index == 2 }!
        XCTAssertFalse(handle.isHidden)
        let corner = model.marks[3].start // a pu s'aimanter au quadrillage
        _ = location(400, 380) // défile d'abord
        let from = handle.convert(CGPoint(x: 16, y: 16), to: nil), to = location(corner.x, corner.y - 60)
        NSApp.postEvent(mouse(.leftMouseDragged, to), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, to), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, from)); pump()
        XCTAssertEqual(model.measure, "90°")
        XCTAssertEqual(model.marks.count, 4)
        // Le repère se déplace en « Écrire », et on écrit dessus d'un clic.
        model.choose(.write)
        drag(CGPoint(x: o.x - 60, y: o.y + 50), CGPoint(x: o.x - 60, y: o.y + 60))
        XCTAssertEqual(model.maths[0].baseline, axes.baseline + 10, accuracy: 1)
        click(o.x - 60, o.y + 50); XCTAssertNotNil(model.editingID)
        model.choose(.eraser); click(o.x - 60, o.y + 50); XCTAssertTrue(model.maths.isEmpty)
    }

    func testHighlighterFitsTitles() throws {
        model.choose(.highlight)
        drag(CGPoint(x: 55, y: 98), CGPoint(x: 300, y: 100)) // titre en 20 points
        drag(CGPoint(x: 75, y: 178), CGPoint(x: 130, y: 178))
        XCTAssertGreaterThan(model.marks[0].width, model.marks[1].width + 4)
        XCTAssertLessThan(model.marks[0].frame.minY, 105 - 15)
        XCTAssertGreaterThan(model.marks[0].frame.maxY, 105 + 3)
    }

    func testMovingWhileTypingKeepsTyping() throws {
        click(190, 180); try type("dort")
        let grip = views(GripView.self)[0]
        XCTAssertFalse(grip.isHidden)
        let from = grip.convert(CGPoint(x: 20, y: 15), to: nil)
        let to = CGPoint(x: from.x + 60, y: from.y)
        NSApp.postEvent(mouse(.leftMouseDragged, to), atStart: false)
        NSApp.postEvent(mouse(.leftMouseUp, to), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, from)); pump()
        XCTAssertGreaterThan(model.items[0].x, 215)
        try type("!")
        XCTAssertEqual(model.items[0].text, "dort!")
        model.endEditing(); model.undo()
        XCTAssertTrue(model.items.isEmpty)
    }

    func testMoreTools() throws {
        model.toggle(.geometry); try snapshot("h1-panneau"); model.toggle(.geometry)
        model.toggle(.maths); try snapshot("h2-maths"); model.toggle(.maths)
        model.toggle(.more); try snapshot("m1-plus")
        model.choose(.strike); drag(CGPoint(x: 75, y: 178), CGPoint(x: 130, y: 182))
        let strike = try XCTUnwrap(model.marks.last)
        XCTAssertEqual(strike.start.y, strike.end.y)
        XCTAssertLessThan(strike.start.y, 181)
        model.choose(.rectangle); drag(CGPoint(x: 60, y: 440), CGPoint(x: 300, y: 500))
        XCTAssertEqual(model.marks.last?.kind, .rectangle)
        model.choose(.pen); drag(CGPoint(x: 320, y: 640), CGPoint(x: 400, y: 680))
        XCTAssertEqual(model.marks.count, 2) // le crayon veut plus de deux points
        let path = (0...20).map { location(320 + CGFloat($0) * 5, 640) }
        for p in path.dropFirst() { NSApp.postEvent(mouse(.leftMouseDragged, p), atStart: false) }
        NSApp.postEvent(mouse(.leftMouseUp, path.last!), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, path[0])); pump()
        XCTAssertEqual(model.marks.last?.kind, .pen)
        model.chooseStamp("COD"); click(430, 640); click(480, 640)
        XCTAssertEqual(model.items.map(\.text), ["COD", "COD"])
        model.choose(.write); try snapshot("m2-traces")
    }

    func testPicture() throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        model.addImage(rep.representation(using: .png, properties: [:])!)
        let image = try XCTUnwrap(model.currentMark)
        XCTAssertEqual(image.kind, .image)
        XCTAssertEqual(image.box.width / image.box.height, 1.5, accuracy: 0.01)
        model.undo(); XCTAssertTrue(model.marks.isEmpty)
        model.addImage(Data([1, 2, 3])); XCTAssertNotNil(model.notice)
    }

    func testTypingIsNeverChanged() throws {
        click(60, 472)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertFalse(editor.isContinuousSpellCheckingEnabled || editor.isAutomaticSpellingCorrectionEnabled || editor.isAutomaticTextCompletionEnabled)
        XCTAssertEqual(editor.inlinePredictionType, .no)
        try type("Il y a bocoup de fot "); pump(0.5)
        XCTAssertEqual(model.current?.text, "Il y a bocoup de fot ") // rien n'est changé
        try snapshot("a1-mots")
        model.endEditing()
    }

    /// La page affichée a-t-elle du contenu ?
    private func hasInk(_ index: Int) -> Bool {
        let rep = NSBitmapImageRep(cgImage: PageRendering.image(page: model.pdf.page(at: index)!, items: [], width: 200)!)
        return (0..<rep.pixelsHigh).contains { y in (0..<rep.pixelsWide).contains { rep.colorAt(x: $0, y: y)!.brightnessComponent < 0.9 || rep.colorAt(x: $0, y: y)!.saturationComponent > 0.05 } }
    }

    func testPages() throws {
        XCTAssertTrue(model.canTransform(0))
        let width = model.pdf.page(at: 0)!.displaySize.width
        model.rotatePage(0); pump(0.3)
        XCTAssertGreaterThan(model.pdf.page(at: 0)!.displaySize.width, width)
        for _ in 0..<3 { model.rotatePage(0) }; pump(0.3)
        model.toggleCleaning(0)
        for _ in 0..<40 where !model.isCleaned(0) { pump(0.25) }
        XCTAssertTrue(model.isCleaned(0))
        try snapshot("p1-nettoyee")
        XCTAssertTrue(hasInk(0))
        model.toggleCleaning(0); pump(0.3)
        XCTAssertFalse(model.isCleaned(0))
        click(190, 180); try type("dort"); model.endEditing()
        XCTAssertFalse(model.canTransform(0))
        model.addSheet(.seyes); pump(0.4)
        XCTAssertEqual(model.pageCount, 2)
        XCTAssertEqual(model.visiblePage, 1)
        XCTAssertTrue(hasInk(0)); XCTAssertTrue(hasInk(1))
        try snapshot("p2-page")
        model.canvas?.show(page: 0); pump(0.2); XCTAssertEqual(model.visiblePage, 0)
        model.canvas?.show(page: 1); model.removePage(1); XCTAssertEqual(model.pageCount, 1)
        XCTAssertEqual(model.items.map(\.text), ["dort"])
    }

    /// Une image disque joue le rôle de la clé.
    func testUSBKey() throws {
        func hdiutil(_ arguments: String...) throws {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = arguments
            p.standardOutput = nil; try p.run(); p.waitUntilExit()
            XCTAssertEqual(p.terminationStatus, 0, arguments.joined(separator: " "))
        }
        let disk = dir.appendingPathComponent("cle.dmg"), volume = URL(fileURLWithPath: "/Volumes/PDFDYSTEST")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try hdiutil("create", "-size", "8m", "-fs", "MS-DOS", "-volname", "PDFDYSTEST", disk.path)
        try hdiutil("attach", "-noautoopen", disk.path)
        defer { try? hdiutil("detach", "-force", volume.path) }
        pump(1); app.usb.refresh()
        let key = try XCTUnwrap(app.usb.keys.first { $0.name == "PDFDYSTEST" }, "\(app.usb.keys)")
        try FileManager.default.copyItem(at: Self.sample, to: volume.appendingPathComponent("Fiche.pdf"))
        try Data("x".utf8).write(to: volume.appendingPathComponent("notes.txt"))
        XCTAssertEqual(USBKeys.files(in: key.url).map(\.lastPathComponent), ["Fiche.pdf"])
        let target = USBKeys.freeURL(for: "Fiche.pdf", in: key.url)
        XCTAssertEqual(target.lastPathComponent, "Fiche 2.pdf")
        XCTAssertTrue(app.export(to: target, key: key))
        XCTAssertEqual(PDFDocument(url: target)?.pageCount, 1)
        try snapshot("u1-rendu")
        XCTAssertFalse(app.export(to: volume.appendingPathComponent("absent/x.pdf")))
        XCTAssertNotNil(app.error); app.error = nil
        // La même, remplie par une scannette puis branchée en lecture seule.
        let folder = volume.appendingPathComponent("DCIM/100MEDIA")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let page = try XCTUnwrap(PageRendering.image(page: XCTUnwrap(model.pdf.page(at: 0)), items: [], width: 800))
        for name in ["IMG_0001.JPG", "IMG_0002.JPG"] {
            try XCTUnwrap(NSBitmapImageRep(cgImage: page).representation(using: .jpeg, properties: [.compressionFactor: name.contains("1") ? 0.5 : 0.8])).write(to: folder.appendingPathComponent(name))
        }
        try hdiutil("detach", "-force", volume.path)
        try hdiutil("attach", "-noautoopen", "-readonly", disk.path)
        pump(1); app.usb.refresh()
        let scanner = try XCTUnwrap(app.usb.keys.first { $0.name == "PDFDYSTEST" })
        XCTAssertTrue(scanner.isReadOnly); XCTAssertTrue(scanner.isScanner)
        let files = USBKeys.files(in: scanner.url), second = try XCTUnwrap(files.first { $0.lastPathComponent == "IMG_0002.JPG" })
        let first = try XCTUnwrap(files.first { $0.lastPathComponent == "IMG_0001.JPG" })
        let host = NSHostingView(rootView: USBView(app: app, key: scanner, chosen: [second, first]))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let sheet = NSWindow(contentRect: host.frame, styleMask: .titled, backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false; sheet.contentView = host; sheet.orderFront(nil); pump(1.5)
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let shot = XCTAttachment(data: rep.representation(using: .png, properties: [:])!, uniformTypeIdentifier: "public.png")
        shot.name = "u2-scannette"; shot.lifetime = .keepAlways; add(shot); sheet.close()
        app.open(files: [second, first])
        XCTAssertEqual(app.current?.pageCount, 2)
        XCTAssertTrue(app.isOrganizing); app.isOrganizing = false
        app.close()
    }

    func testSheetsLookRight() throws {
        for (name, view) in [("r1-rendre", AnyView(RenderView(app: app))), ("r2-fiche", AnyView(FicheInfoView(app: app, fiche: model.fiche))),
                             ("r3-profil", AnyView(ProfileView(app: app)))] {
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            let sheet = NSWindow(contentRect: host.frame, styleMask: .titled, backing: .buffered, defer: false)
            sheet.isReleasedWhenClosed = false; sheet.contentView = host; pump(0.3)
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            let a = XCTAttachment(data: rep.representation(using: .png, properties: [:])!, uniformTypeIdentifier: "public.png")
            a.name = name; a.lifetime = .keepAlways; add(a)
        }
        app.profile = Profile(firstName: "Léa", lastName: "Martin", className: "4e B")
        app.update(model.fiche, title: "Grammaire", subject: "Français")
        XCTAssertTrue(app.fileName.hasSuffix("Français - Grammaire.pdf"), app.fileName)
        let photo = PageRendering.image(page: model.pdf.page(at: 0)!, items: [], width: 1000)!
        let scan = try XCTUnwrap(PageCleaner.clean(photo))
        app.open(scans: [scan, scan]); pump(0.3)
        XCTAssertEqual(model.pageCount, 2)
        XCTAssertTrue(hasInk(0)); XCTAssertTrue(hasInk(1))
        XCTAssertTrue(model.fiche.content.title.hasPrefix("Scan du"), model.fiche.content.title)
    }

    func testReorderingPages() throws {
        click(190, 180); try type("dort"); model.endEditing()
        // Trois images et un PDF ajoutés d'un coup.
        let folder = dir.appendingPathComponent("scans")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = NSBitmapImageRep(cgImage: PageRendering.image(page: model.pdf.page(at: 0)!, items: [], width: 600)!)
        let urls = ["scan 10.png", "scan 2.jpg", "scan 1.tiff"].map(folder.appendingPathComponent)
        try picture.representation(using: .png, properties: [:])!.write(to: urls[0])
        try picture.representation(using: .jpeg, properties: [:])!.write(to: urls[1])
        try picture.representation(using: .tiff, properties: [:])!.write(to: urls[2])
        XCTAssertEqual(AppModel.sorted(urls).map(\.lastPathComponent), ["scan 1.tiff", "scan 2.jpg", "scan 10.png"])
        model.addFiles(AppModel.sorted(urls) + [Self.sample]); pump(0.4)
        XCTAssertEqual(model.pageCount, 5)
        XCTAssertEqual(model.pdf.pageCount, 5)
        for i in 0..<5 { XCTAssertTrue(hasInk(i), "page \(i)") }

        // La réponse suit sa page.
        model.movePage(0, to: 3); pump(0.3)
        XCTAssertEqual(model.items.map(\.page), [3])
        XCTAssertEqual(model.visiblePage, 3)
        try snapshot("q1-ordre")
        model.removePage(3); XCTAssertEqual(model.items.count, 0); XCTAssertEqual(model.pageCount, 4)
        XCTAssertTrue(model.canUndoPages)
        model.undo(); XCTAssertEqual(model.items.map(\.page), [3])
        model.undo(); XCTAssertEqual(model.items.map(\.page), [0]); pump(0.3)
        model.redo(); XCTAssertEqual(model.items.map(\.page), [3]); pump(0.3)

        // Tout est retrouvé à la réouverture.
        let pages = model.pages
        let host = NSHostingView(rootView: OrganizerView(app: app, model: model))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let sheet = NSWindow(contentRect: host.frame, styleMask: .titled, backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false; sheet.contentView = host; sheet.orderFront(nil); pump(1)
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let a = XCTAttachment(data: rep.representation(using: .png, properties: [:])!, uniformTypeIdentifier: "public.png")
        a.name = "q2-pages"; a.lifetime = .keepAlways; add(a); sheet.close()
        app.close(); app.open(try XCTUnwrap(app.recents.first))
        XCTAssertEqual(model.pages, pages)
        XCTAssertEqual(model.items.map(\.page), [3])
        XCTAssertEqual(PDFDocument(data: try XCTUnwrap(model.exportedPDF()))?.pageCount, 5)

        // Un fichier illisible n'ajoute rien.
        let bad = folder.appendingPathComponent("faux.png"); try Data("x".utf8).write(to: bad)
        model.addFiles([urls[0], bad]); XCTAssertEqual(model.pageCount, 5); XCTAssertNotNil(model.notice)
        // Réunir des fichiers montre l'ordre, une seule fois.
        app.open(files: AppModel.sorted(urls)); XCTAssertTrue(app.isOrganizing); XCTAssertEqual(model.pageCount, 3)
        app.isOrganizing = false
        app.open(files: AppModel.sorted(urls)); XCTAssertFalse(app.isOrganizing)
    }

    private func key(_ code: UInt16) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                     characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        window.firstResponder?.keyDown(with: event); pump()
    }

    func testPolygonAndSymmetry() throws {
        // Triangle rectangle fermé en revenant au premier sommet.
        model.choose(.polygon)
        click(100, 600); click(185, 601); click(100, 540)
        XCTAssertEqual(model.openPath?.points?.count, 3)
        XCTAssertEqual(model.openPath?.points?[1].y, 600) // redressé
        click(103, 598)
        XCTAssertNil(model.openPath)
        XCTAssertEqual(model.marks.count, 1)
        XCTAssertEqual(model.marks[0].isClosed, true)
        // Codage de l'angle droit, puis d'un côté : 1, 2, 3 traits, puis rien.
        model.choose(.code)
        click(102, 598); XCTAssertEqual(model.marks.last?.kind, .rightAngle)
        for expected in [1, 2, 3] { click(142, 600); XCTAssertEqual(model.marks.last?.count, expected) }
        click(142, 600); XCTAssertEqual(model.marks.last?.kind, .rightAngle)
        // Symétrie axiale : une droite tracée sert d'axe.
        model.choose(.line); drag(CGPoint(x: 240, y: 530), CGPoint(x: 240, y: 610))
        model.choose(.mirror); click(241, 570)
        XCTAssertNotNil(model.reference)
        click(142, 600)
        let image = try XCTUnwrap(model.marks.last)
        XCTAssertEqual(image.kind, .polygon)
        XCTAssertEqual(image.start.x, 380, accuracy: 0.5)
        click(200, 640); XCTAssertEqual(try XCTUnwrap(model.marks.last).start.x, 280, accuracy: 0.5) // un point du papier
        // Symétrie centrale.
        model.choose(.turn); click(300, 660); click(142, 600)
        XCTAssertEqual(try XCTUnwrap(model.marks.last).start.x, 500, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(model.marks.last).start.y, 720, accuracy: 0.5)
        try snapshot("i1-symetries")
        let count = model.marks.count
        model.undo(); XCTAssertEqual(model.marks.count, count - 1)
        // Entrée termine un polygone ouvert ; un point seul disparaît.
        model.choose(.polygon); click(60, 740); XCTAssertNotNil(model.openPath); key(36)
        XCTAssertNil(model.openPath); XCTAssertEqual(model.marks.count, count - 1)
    }

    func testPerpendicularAndParallel() throws {
        // En glissant le long d'une ligne imprimée de la fiche (y ≈ 480).
        model.choose(.perpendicular)
        drag(CGPoint(x: 80, y: 483), CGPoint(x: 400, y: 478))
        guard case let .axis(axis)? = model.reference?.symmetry else { return XCTFail("pas de droite") }
        XCTAssertEqual(axis.unit.dy, 0, accuracy: 0.004)
        click(250, 420)
        XCTAssertNil(model.reference)
        XCTAssertEqual(model.marks.map(\.kind), [.line, .rightAngle])
        XCTAssertEqual(model.marks[0].start.x, 250, accuracy: 0.6)
        XCTAssertEqual(model.marks[0].end.y, 420, accuracy: 0.6)
        model.undo(); XCTAssertTrue(model.marks.isEmpty) // une seule action
        model.choose(.segment); drag(CGPoint(x: 100, y: 600), CGPoint(x: 200, y: 640))
        model.choose(.parallel); click(150, 620); click(300, 600)
        let a = model.marks[0].edges[0].unit, b = try XCTUnwrap(model.marks.last).edges[0].unit
        XCTAssertEqual(abs(a.dx * b.dx + a.dy * b.dy), 1, accuracy: 0.0001)
        try snapshot("i2-paralleles")
    }

    func testCurveAndSolids() throws {
        let cm: CGFloat = 72 / 2.54
        model.place(.axes); click(300, 600)
        let axes = model.maths[0], o = CGPoint(x: axes.frame.minX + MathLayout(axes).axesOrigin!.x, y: axes.frame.minY + MathLayout(axes).axesOrigin!.y)
        model.choose(.curve)
        for (x, y) in [(-2, 3), (0, -1), (-1, 0), (1, 0), (2, 3)] as [(CGFloat, CGFloat)] { click(o.x + x * cm + 2, o.y - y * cm - 2) }
        XCTAssertEqual(model.openPath?.points?.count, 5)
        XCTAssertEqual(try XCTUnwrap(model.openPath?.points?[2]).x, o.x, accuracy: 0.1) // aimanté au quadrillage
        model.undo(); XCTAssertEqual(model.openPath?.points?.count, 4)
        model.redo(); XCTAssertEqual(model.openPath?.points?.count, 5)
        key(36); XCTAssertNil(model.openPath)
        try snapshot("i3-courbe")
        for (i, solid) in Solid.allCases.enumerated() {
            model.chooseSolid(solid)
            let x = 60 + CGFloat(i % 4) * 125, y = 300 + CGFloat(i / 4) * 110
            drag(CGPoint(x: x, y: y), CGPoint(x: x + 95, y: y + 90))
            XCTAssertEqual(model.marks.last?.solid, solid)
        }
        model.choose(.write); try snapshot("i4-solides")
        // Repris par un coin.
        let ball = try XCTUnwrap(model.marks.last)
        click(ball.box.minX + 0.5, ball.box.midY)
        XCTAssertEqual(model.selectedID, ball.id)
        model.chooseSolid(.cone); click(480, 720); XCTAssertEqual(model.marks.last?.solid, .cone)
        XCTAssertNotNil(model.exportedPDF())
    }

    func testCameraPrefersPortrait() {
        let sizes = [CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 1920), CGSize(width: 1760, height: 1328), CGSize(width: 1328, height: 1760)]
        XCTAssertEqual(Camera.bestFormat(sizes), 3)
        XCTAssertEqual(Camera.bestFormat([sizes[0]]), 0)
        XCTAssertNil(Camera.bestFormat([]))
    }

    func testAutomaticPhoto() {
        var shutter = AutoShutter()
        let start = Date(), sheet = [CGPoint(x: 0.1, y: 0.9), CGPoint(x: 0.8, y: 0.9), CGPoint(x: 0.8, y: 0.1), CGPoint(x: 0.1, y: 0.1)]
        func at(_ t: TimeInterval) -> Date { start.addingTimeInterval(t) }
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(0)))
        XCTAssertFalse(shutter.update(corners: sheet, isGood: false, at: at(0.6))) // elle a bougé : on recommence
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(0.7)))
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(1.4)))
        XCTAssertTrue(shutter.update(corners: sheet, isGood: true, at: at(1.6)))
        shutter.didShoot(sheet)
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(5))) // une seule photo par feuille
        XCTAssertFalse(shutter.update(corners: nil, isGood: false, at: at(5.1))) // perdue un instant
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(5.3)))
        XCTAssertTrue(shutter.isDone)
        XCTAssertFalse(shutter.update(corners: nil, isGood: false, at: at(6)))
        XCTAssertFalse(shutter.update(corners: nil, isGood: false, at: at(6.6))) // baissée
        XCTAssertFalse(shutter.isDone)
        XCTAssertFalse(shutter.update(corners: sheet, isGood: true, at: at(8)))
        XCTAssertTrue(shutter.update(corners: sheet, isGood: true, at: at(8.9)))
    }

    func testDoubleClickOnTopZooms() throws {
        window.styleMask.insert(.resizable)
        func press(_ x: CGFloat, fromTop y: CGFloat, clicks: Int) {
            let p = CGPoint(x: x, y: window.contentView!.bounds.height - y)
            NSApp.postEvent(mouse(.leftMouseUp, p, clicks: clicks), atStart: false)
            window.sendEvent(mouse(.leftMouseDown, p, clicks: clicks)); pump(0.6)
        }
        let before = window.frame, screen = try XCTUnwrap(window.screen).visibleFrame
        press(600, fromTop: 45, clicks: 2)
        XCTAssertEqual(window.frame.width, screen.width, accuracy: 2)
        XCTAssertEqual(window.frame.height, screen.height, accuracy: 2)
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
        press(600, fromTop: 45, clicks: 2) // comme avant
        XCTAssertEqual(window.frame.width, before.width, accuracy: 2)
        // Sur le texte sous le titre, et sur l'accueil.
        press(180, fromTop: 44, clicks: 2); XCTAssertEqual(window.frame.width, screen.width, accuracy: 2)
        press(180, fromTop: 44, clicks: 2); XCTAssertEqual(window.frame.width, before.width, accuracy: 2)
        app.close(); pump(0.4)
        press(600, fromTop: 34, clicks: 2); XCTAssertEqual(window.frame.width, screen.width, accuracy: 2)
    }

    func testOnlyLatestFilesAreListed() throws {
        let folder = dir.appendingPathComponent("cle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 1...40 {
            let url = folder.appendingPathComponent("IMG_\(n).JPG")
            try Data().write(to: url)
            // Les 30 premières à des dates croissantes, les dernières toutes à la même.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(min(n, 30)) * 60)], ofItemAtPath: url.path)
        }
        XCTAssertEqual(USBKeys.files(in: folder).map(\.lastPathComponent), (16...40).reversed().map { "IMG_\($0).JPG" })
        // Scannette : l'horloge est repartie en 2011, le numéro fait foi.
        let scanner = dir.appendingPathComponent("scannette/DCIM")
        try FileManager.default.createDirectory(at: scanner, withIntermediateDirectories: true)
        for (name, year) in [("IMAG0098.PDF", 2025.0), ("IMAG0139.PDF", 2011), ("IMAG0140.JPG", 2011), ("Maths.pdf", 2026)] {
            let url = scanner.appendingPathComponent(name)
            try Data().write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: (year - 1970) * 31_557_600)], ofItemAtPath: url.path)
        }
        XCTAssertEqual(USBKeys.files(in: scanner, isScanner: true).map(\.lastPathComponent), ["IMAG0140.JPG", "IMAG0139.PDF", "IMAG0098.PDF", "Maths.pdf"])
    }

    func testScannerPagesAreReadyToWrite() async throws {
        let photo = PageRendering.image(page: model.pdf.page(at: 0)!, items: [], width: 1000)!
        let urls = try (1...2).map { n -> URL in
            let url = dir.appendingPathComponent("IMAG000\(n).JPG")
            try NSBitmapImageRep(cgImage: photo).representation(using: .jpeg, properties: [.compressionFactor: n == 1 ? 0.6 : 0.9])!.write(to: url)
            return url
        }
        await app.open(scannerFiles: urls)
        XCTAssertNil(app.error)
        XCTAssertEqual(model.pageCount, 2)
        XCTAssertTrue(model.isCleaned(0) && model.isCleaned(1))
        XCTAssertTrue(model.fiche.content.title.hasPrefix("Scan du"))
        XCTAssertTrue(app.isOrganizing); app.isOrganizing = false
        model.toggleCleaning(0); XCTAssertFalse(model.isCleaned(0)) // retour au scan d'origine
    }

    // MARK: Mises à jour

    @discardableResult
    func run(_ tool: String, _ arguments: String...) throws -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        try p.run(); p.waitUntilExit(); return p.terminationStatus
    }

    /// Une fausse app, signée, et son zip.
    func fakeApp(_ folder: String, version: String) throws -> (app: URL, zip: URL) {
        let app = dir.appendingPathComponent("\(folder)/PdfDys.app"), macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: macOS.appendingPathComponent("PdfDys").path)
        let info: NSDictionary = ["CFBundleIdentifier": "co.yoandev.PdfDys", "CFBundleExecutable": "PdfDys", "CFBundleShortVersionString": version]
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertEqual(try run("/usr/bin/codesign", "--force", "--sign", "-", app.path), 0)
        let zip = dir.appendingPathComponent("\(folder).zip")
        XCTAssertEqual(try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path), 0)
        return (app, zip)
    }

    func testUpdateMustBeTheSameApp() throws {
        let good = try fakeApp("bonne", version: "9.0"), other = try fakeApp("autre", version: "9.1")
        let identity = try Updater.identity(of: good.app)
        let app = try Updater.unpack(good.zip, version: AppVersion("9.0")!, like: identity)
        XCTAssertTrue(FileManager.default.fileExists(atPath: app.path))
        try? FileManager.default.removeItem(at: app.deletingLastPathComponent())
        XCTAssertThrowsError(try Updater.unpack(good.zip, version: AppVersion("9.2")!, like: identity), "mauvaise version")
        XCTAssertThrowsError(try Updater.unpack(other.zip, version: AppVersion("9.1")!, like: identity), "autre signature")
        XCTAssertThrowsError(try Updater.unpack(Self.sample, version: AppVersion("9.0")!, like: identity), "pas un zip")
    }

    func testUpdateReplacesTheAppOnceItHasQuit() throws {
        let old = try fakeApp("Applications", version: "1.0").app, new = try fakeApp("nouvelle", version: "2.0").app
        try run("/usr/bin/xattr", "-w", "com.apple.quarantine", "0083;0;Safari;", new.path)
        let version = { NSDictionary(contentsOf: old.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
        let running = Process(); running.executableURL = URL(fileURLWithPath: "/bin/sleep"); running.arguments = ["30"]
        try running.run()
        let swap = try Updater.swap(old, with: new, after: running.processIdentifier, opener: "/usr/bin/true")
        pump(0.6); XCTAssertEqual(version(), "1.0") // l'app est encore ouverte
        running.terminate(); running.waitUntilExit(); swap.waitUntilExit()
        XCTAssertEqual(version(), "2.0")
        XCTAssertNotEqual(try run("/usr/bin/xattr", "-p", "com.apple.quarantine", old.path), 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path), ["PdfDys.app"])

        // Nouvelle version introuvable : l'ancienne reste en place.
        try Updater.swap(old, with: dir.appendingPathComponent("absente/PdfDys.app"), after: running.processIdentifier, opener: "/usr/bin/true").waitUntilExit()
        XCTAssertEqual(version(), "2.0")
    }

    func testUpdateIsOfferedOnlyOnHome() throws {
        let json = #"{"tag_name":"v9.0.0","html_url":"https://example.com","assets":[{"name":"PdfDys-9.0.0.zip","browser_download_url":"https://example.com/a.zip"}]}"#
        app.updater.offer(Release(json: Data(json.utf8)))
        XCTAssertTrue(app.isBusy)
        try snapshot("w1-fiche-sans-bandeau")
        app.close()
        XCTAssertFalse(app.isBusy)
        for (name, look) in [("w2-bandeau-clair", NSAppearance.Name.aqua), ("w3-bandeau-sombre", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            window.contentView = NSHostingView(rootView: VStack { UpdateBanner(app: app).padding(48); Spacer() }.background(Theme.desk))
            try snapshot(name)
        }
        app.updater.dismiss()
        XCTAssertNil(app.updater.available)
    }
}
