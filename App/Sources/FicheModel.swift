import AppKit
import Observation
import PDFKit
import PdfDysCore

enum Tool: CaseIterable {
    case write, highlight, ellipse, underline, arrow, link, eraser
    // Rangés dans le panneau Maths
    case curve, place
    // Rangés dans le panneau Géométrie
    case point, segment, line, ray, polygon, circle, angle, perpendicular, parallel, code, mirror, turn, solid
    // Rangés dans le panneau Plus
    case strike, rectangle, pen, stamp

    static let maths: [Tool] = [.curve, .place]
    static let geometry: [Tool] = [.point, .segment, .line, .ray, .polygon, .circle, .angle, .perpendicular, .parallel, .code, .mirror, .turn, .solid]
    static let more: [Tool] = [.strike, .rectangle, .pen, .stamp]
    static let bar: [Tool] = [.write, .highlight, .ellipse, .underline, .arrow, .link, .eraser]

    var kind: MarkItem.Kind? {
        switch self {
        case .write, .eraser, .place, .stamp: nil
        case .strike: .strike
        case .rectangle: .rectangle
        case .pen: .pen
        case .segment: .segment
        case .line, .perpendicular, .parallel: .line
        case .ray: .ray
        case .polygon: .polygon
        case .curve: .curve
        case .solid: .solid
        case .code: .ticks
        case .mirror, .turn: .point
        case .circle: .circle
        case .angle: .angle
        case .point: .point
        case .highlight: .highlight
        case .ellipse: .ellipse
        case .underline: .underline
        case .arrow: .arrow
        case .link: .link
        }
    }

    var title: String {
        switch self {
        case .write: "Écrire"
        case .highlight: "Surligner"
        case .ellipse: "Entourer"
        case .underline: "Souligner"
        case .arrow: "Flèche"
        case .link: "Relier"
        case .eraser: "Gomme"
        case .segment: "Segment"
        case .circle: "Cercle"
        case .angle: "Angle"
        case .point: "Point"
        case .place: "Placer"
        case .line: "Droite"
        case .ray: "Demi-droite"
        case .polygon: "Polygone"
        case .curve: "Courbe"
        case .solid: "Solide"
        case .perpendicular: "Perpendiculaire"
        case .parallel: "Parallèle"
        case .code: "Codage"
        case .mirror: "Symétrie axiale"
        case .turn: "Symétrie centrale"
        case .strike: "Barrer"
        case .rectangle: "Encadrer"
        case .pen: "Crayon"
        case .stamp: "Étiquette"
        }
    }

    var icon: String {
        switch self {
        case .write: "character.cursor.ibeam"
        case .highlight: "highlighter"
        case .ellipse: "oval"
        case .underline: "underline"
        case .arrow: "arrow.up.right"
        case .link: "point.topleft.down.to.point.bottomright.curvepath"
        case .eraser: "eraser"
        case .segment: "line.diagonal"
        case .circle: "circle"
        case .angle: "angle"
        case .point: "xmark"
        case .place: "plus.viewfinder"
        case .curve: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .solid: "cube"
        case .line, .ray, .polygon, .perpendicular, .parallel, .code, .mirror, .turn: "line.diagonal"
        case .strike: "strikethrough"
        case .rectangle: "rectangle"
        case .pen: "scribble"
        case .stamp: "tag"
        }
    }

    var hint: String {
        switch self {
        case .write: "Clique sur la feuille et écris"
        case .highlight: "Glisse sur les mots à surligner"
        case .ellipse: "Glisse sur le mot à entourer"
        case .underline: "Glisse sous les mots à souligner"
        case .arrow: "Glisse du départ vers la pointe"
        case .link: "Clique au départ, puis à l'arrivée"
        case .eraser: "Clique sur ce que tu veux effacer"
        case .segment: "Glisse d'un bout à l'autre du segment"
        case .circle: "Glisse du centre vers le bord"
        case .angle: "Glisse du sommet le long du premier côté, puis règle le second"
        case .point: "Clique où placer le point"
        case .place: "Clique où tu veux le placer"
        case .line: "Glisse d'un point à l'autre de la droite"
        case .ray: "Glisse de l'origine vers un autre point"
        case .polygon: "Clique chaque sommet, puis reviens sur le premier"
        case .curve: "Clique les points de la courbe, puis Entrée"
        case .solid: "Glisse pour choisir la taille, ou clique"
        case .perpendicular, .parallel: "D'abord la droite : clique dessus, ou glisse le long si elle est imprimée"
        case .code: "Clique un côté ou un angle droit. Glisse le long d'un côté imprimé"
        case .mirror: "D'abord l'axe : clique dessus, ou glisse le long s'il est imprimé"
        case .turn: "D'abord le centre : clique dessus"
        case .strike: "Glisse sur les mots à barrer"
        case .rectangle: "Glisse d'un coin à l'autre du cadre"
        case .pen: "Dessine en gardant le doigt appuyé"
        case .stamp: "Clique à chaque endroit où la poser"
        }
    }
}

enum Panel { case maths, geometry, more }

/// La fiche ouverte : ses textes, ses tracés, la sélection, l'annulation et la sauvegarde.
@MainActor @Observable
final class FicheModel {
    static let textSizes: [CGFloat] = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 40]
    static let bandSizes: [CGFloat] = [10, 12, 14, 16, 18, 20, 24, 28, 34, 40]
    static let strokeSizes: [CGFloat] = [1, 2, 3, 4, 6]

    struct Snapshot: Equatable {
        var items: [TextItem]
        var marks: [MarkItem]
        var maths: [MathItem]
        var pages: [PageSource] = []
    }

    private(set) var fiche: Fiche
    private(set) var pdf: PDFDocument
    /// Change quand les pages changent : l'affichage est alors reconstruit.
    private(set) var revision = 0
    var visiblePage = 0
    private(set) var pages: [PageSource] = []
    @ObservationIgnored private(set) var startPage = 0
    private(set) var isCleaning = false
    var notice: String?
    private(set) var stamp = ""
    private(set) var solid = Solid.cube
    /// Polygone ou courbe en cours, point par point.
    private(set) var pathID: UUID?
    var openPath: MarkItem? { marks.first { $0.id == pathID } }
    /// Droite, axe ou centre désigné en premier.
    var reference: (page: Int, symmetry: Symmetry)?
    private(set) var items: [TextItem]
    private(set) var marks: [MarkItem]
    private(set) var maths: [MathItem]
    private(set) var tool = Tool.write
    private(set) var panel: Panel?
    var isMathPanelOpen: Bool { panel == .maths }
    /// Symbole choisi avant d'avoir cliqué : il ouvrira le prochain texte.
    private(set) var pendingSymbol: String?
    /// Longueur ou angle du tracé en cours, comme lu sur la règle ou le rapporteur.
    var draftMeasure: String?
    private var placing: (kind: MathItem.Kind, part: MathPart.Kind)?
    private(set) var editingMathID: UUID?
    private(set) var selectedID: UUID?
    private(set) var editingID: UUID?
    private(set) var defaultInk: Ink
    private(set) var defaultSize: CGFloat
    private var highlightInk = Ink.black // jaune
    private var bandSize: CGFloat? // `nil` : suit la taille du texte imprimé
    private var strokeSize: CGFloat = 2
    /// Étiquette imprimée devant le texte en cours : « Nom : », « Classe : »…
    private(set) var field: Profile.Field?
    private(set) var saveFailed = false
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    @ObservationIgnored let textUndo = UndoManager()
    @ObservationIgnored weak var canvas: CanvasView?
    @ObservationIgnored private let store: FicheStore
    @ObservationIgnored private var beforeEdit = Snapshot(items: [], marks: [], maths: [])
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(fiche: Fiche, store: FicheStore) throws {
        guard let pdf = fiche.document() else { throw FicheError.unreadable }
        self.fiche = fiche
        self.store = store
        self.pdf = pdf
        pages = fiche.pages
        items = fiche.content.items
        marks = fiche.content.marks
        maths = fiche.content.maths
        defaultInk = fiche.content.ink
        defaultSize = fiche.content.size
    }

    var snapshot: Snapshot { Snapshot(items: items, marks: marks, maths: maths, pages: pages) }
    var current: TextItem? { items.first { $0.id == selectedID } }
    var currentMark: MarkItem? { marks.first { $0.id == selectedID } }
    var currentMath: MathItem? { maths.first { $0.id == selectedID } }
    var measure: String? { draftMeasure ?? currentMark?.measure }
    var hasSelection: Bool { current != nil || currentMark != nil || currentMath != nil }
    var canUndo: Bool { !undoStack.isEmpty || editingID != nil }
    var canRedo: Bool {
        guard editingID != nil else { return !redoStack.isEmpty }
        _ = items // `textUndo` n'est pas observable : on se met à jour à chaque frappe
        return textUndo.canRedo
    }

    /// Ce que règlent la couleur et la taille : l'objet choisi, sinon l'outil en main.
    private var target: MarkItem.Kind? {
        if let currentMark { return currentMark.kind }
        return current == nil && currentMath == nil ? tool.kind : nil
    }

    var isHighlighting: Bool { target == .highlight }
    var ink: Ink { current?.ink ?? currentMark?.ink ?? currentMath?.ink ?? (isHighlighting ? highlightInk : defaultInk) }
    var size: CGFloat {
        if let value = current?.size ?? currentMark?.width ?? currentMath?.size { return value }
        return switch target {
        case nil: defaultSize
        case .highlight: bandSize ?? 16
        default: strokeSize
        }
    }
    var sizes: [CGFloat] {
        switch target {
        case nil: Self.textSizes
        case .highlight: Self.bandSizes
        default: Self.strokeSizes
        }
    }
    var sizeLabel: String { target == nil ? "Taille" : "Épaisseur" }

    /// En tête de fiche, ou après une étiquette reconnue, on propose les informations du profil.
    var suggestsProfile: Bool {
        guard editingID != nil, let current, current.isBlank else { return false }
        if field != nil { return true }
        guard current.page == 0, let page = pdf.page(at: 0) else { return false }
        return current.baseline < page.displaySize.height * 0.2
    }

    var hint: String? {
        switch tool {
        case .write:
            if let pendingSymbol { "Clique où écrire \(pendingSymbol)" }
            else { items.isEmpty && marks.isEmpty && maths.isEmpty ? tool.hint : nil }
        case .place, .stamp: tool.hint
        case .eraser: nil
        case .polygon where openPath != nil: "Sommet suivant. Reviens au premier pour fermer, ou Entrée"
        case .curve where openPath != nil: "Point suivant. Entrée pour terminer"
        case .perpendicular, .parallel: reference == nil ? tool.hint : "Maintenant, clique le point par où elle passe"
        case .mirror, .turn: reference == nil ? tool.hint : "Clique la figure ou le point à reproduire. Échap pour terminer"
        case .code: tool.hint
        default: marks.contains { $0.kind == tool.kind } ? nil : tool.hint
        }
    }

    func choose(_ tool: Tool) {
        finishPath()
        reference = nil
        select(nil)
        self.tool = tool
        panel = nil
        pendingSymbol = nil
        placing = nil
        canvas?.toolChanged()
    }

    // MARK: Maths

    func toggleMathPanel() { toggle(.maths) }

    func toggle(_ wanted: Panel) {
        let opens = panel != wanted
        if opens, tool != .write { choose(.write) }
        panel = opens ? wanted : nil
        pendingSymbol = nil
    }

    func place(_ kind: MathItem.Kind, part: MathPart.Kind = .fraction) {
        choose(.place)
        placing = (kind, part)
    }

    /// Dans une expression en cours, s'ajoute au curseur ; sinon, on choisit où la poser.
    func addPart(_ part: MathPart.Kind) {
        if editingMathID != nil, currentMath?.kind == .expression {
            canvas?.insertPart(part)
            panel = nil
        } else {
            place(.expression, part: part)
        }
    }

    func insertSymbol(_ symbol: String) {
        if editingID != nil || editingMathID != nil {
            canvas?.insertSymbol(symbol)
        } else {
            pendingSymbol = pendingSymbol == symbol ? nil : symbol
        }
    }

    func placeMath(page: Int, x: CGFloat, baseline: CGFloat, snapped: CGFloat?, isOnBlank: Bool = false) {
        guard let placing, let size = pdf.page(at: page)?.displaySize else { return }
        choose(.write)
        // Une fraction se pose sur la ligne ; le reste, à l'endroit exact du clic.
        var item = MathItem(page: page, kind: placing.kind, x: x, baseline: placing.kind == .expression ? snapped ?? baseline : baseline,
                            size: placing.kind == .axes || placing.kind == .numberLine ? 14 : defaultSize,
                            ink: defaultInk, part: placing.part)
        while item.kind == .axes, item.frame.width > size.width - 20, item.columns > 2 { item.columns -= 1 }
        while item.kind == .numberLine, item.x + item.frame.width > size.width - 10, item.columns > 3 { item.columns -= 1 }
        if item.kind == .expression, placing.part == .fraction, isOnBlank {
            item.baseline -= item.frame.maxY - item.baseline // au-dessus du trait, pour ne pas être barrée
        }
        if item.kind == .axes { // le clic désigne l'origine
            item.x -= item.frame.width / 2
            item.baseline = baseline
        }
        let frame = item.frame
        item.x = min(max(item.x, 6), max(6, size.width - frame.width - 6))
        item.baseline += max(0, 6 - frame.minY) - max(0, frame.maxY - size.height + 6)
        let old = snapshot
        maths.append(item)
        remember(old)
        selectedID = item.id
        if item.isEditable { editingMathID = item.id }
        refresh()
    }

    func editMath(_ id: UUID) {
        guard editingMathID != id else { return }
        endEditing()
        selectedID = id
        editingMathID = id
        refresh()
    }

    func commitMath(_ item: MathItem) {
        guard let index = maths.firstIndex(where: { $0.id == item.id }) else { return }
        let old = snapshot
        maths[index] = item
        remember(old)
        refresh()
    }

    func applyMath(_ option: MathItem.Option) {
        guard var item = currentMath else { return }
        item.apply(option)
        commitMath(item)
    }

    func replaceLive(_ item: MathItem) {
        guard let index = maths.firstIndex(where: { $0.id == item.id }) else { return }
        maths[index] = item
        refresh()
    }

    // MARK: Écrire

    func startText(page: Int, x: CGFloat, baseline: CGFloat) {
        endEditing()
        beforeEdit = snapshot
        let item = TextItem(page: page, x: x, baseline: baseline, text: pendingSymbol ?? "", size: defaultSize, ink: defaultInk)
        pendingSymbol = nil
        items.append(item)
        field = pdf.page(at: page).flatMap { Profile.Field(page: $0, x: x, baseline: baseline) }
        begin(item.id)
    }

    func edit(_ id: UUID) {
        guard editingID != id, items.contains(where: { $0.id == id }) else { return }
        endEditing()
        beforeEdit = snapshot
        field = nil
        begin(id)
    }

    private func begin(_ id: UUID) {
        textUndo.removeAllActions()
        selectedID = id
        editingID = id
        refresh()
    }

    func type(_ text: String) {
        update(editingID) { $0.text = text }
        refresh()
        scheduleSave()
    }

    func endEditing() {
        if let id = editingMathID {
            editingMathID = nil
            if maths.first(where: { $0.id == id })?.isBlank ?? false {
                maths.removeAll { $0.id == id }
                if selectedID == id { selectedID = nil }
                if undoStack.last == snapshot { undoStack.removeLast() }
            }
            refresh()
        }
        guard let id = editingID else { return }
        editingID = nil
        if items.first(where: { $0.id == id })?.isBlank ?? true {
            items.removeAll { $0.id == id }
            selectedID = nil
        }
        remember(beforeEdit)
        refresh()
    }

    func select(_ id: UUID?) {
        if id == nil || id != editingID && id != editingMathID { endEditing() }
        selectedID = id
        refresh()
    }

    // MARK: Géométrie

    func chooseSolid(_ solid: Solid) {
        choose(.solid)
        self.solid = solid
    }

    /// Ajoute un sommet ou un point de courbe ; le premier commence le tracé.
    func extendPath(page: Int, to p: CGPoint) {
        guard let kind = tool.kind else { return }
        let old = snapshot
        if let index = marks.firstIndex(where: { $0.id == pathID && $0.page == page }) {
            marks[index].append(p)
        } else {
            finishPath()
            let mark = MarkItem(page: page, path: kind, points: [p], width: strokeSize, ink: defaultInk)
            marks.append(mark)
            pathID = mark.id
        }
        remember(old)
        refresh()
    }

    func closePath() {
        guard let index = marks.firstIndex(where: { $0.id == pathID }) else { return }
        let old = snapshot
        marks[index].isClosed = true
        remember(old)
        finishPath()
    }

    func finishPath() {
        guard let id = pathID else { return }
        pathID = nil
        canvas?.cancelPending()
        if let mark = marks.first(where: { $0.id == id }), (mark.points?.count ?? 0) < 2 {
            marks.removeAll { $0.id == id } // un point seul n'est rien
            if undoStack.last == snapshot { undoStack.removeLast() }
        }
        refresh()
        scheduleSave()
    }

    /// Ajoute plusieurs tracés en une seule action à annuler.
    func add(_ new: [MarkItem]) {
        let old = snapshot
        marks += new
        remember(old)
        refresh()
    }

    func buildLine(page: Int, through p: CGPoint) {
        guard let reference, reference.page == page, case let .axis(edge) = reference.symmetry else { return }
        let ink = defaultInk, width = strokeSize, u = edge.unit
        if tool == .parallel {
            let half = max(edge.length / 2, 40)
            add([MarkItem(page: page, kind: .line, start: CGPoint(x: p.x - u.dx * half, y: p.y - u.dy * half),
                          end: CGPoint(x: p.x + u.dx * half, y: p.y + u.dy * half), width: width, ink: ink)])
        } else {
            let foot = edge.foot(of: p), isOn = hypot(foot.x - p.x, foot.y - p.y) < 6
            let n = isOn ? edge.normal : Side(foot, p).unit
            let end = isOn ? CGPoint(x: foot.x + n.dx * 57, y: foot.y + n.dy * 57) : p
            add([MarkItem(page: page, kind: .line, start: foot, end: end, width: width, ink: ink),
                 MarkItem(page: page, rightAngleAt: foot, u, n, width: width, ink: ink)])
        }
        self.reference = nil
        canvas?.showReference()
    }

    /// Image de la figure cliquée ; sur le papier nu, image du point.
    func reflect(_ mark: MarkItem?, page: Int, at p: CGPoint) {
        guard let reference, reference.page == page else { return }
        guard let mark else {
            let image = reference.symmetry.image(of: p)
            add([MarkItem(page: page, kind: .point, start: image, end: image, width: strokeSize, ink: defaultInk)])
            return
        }
        guard let image = reference.symmetry.image(of: mark) else {
            notice = "Cet objet ne se retourne pas. Trace la figure avec Segment, Polygone ou Cercle."
            return
        }
        add([image])
    }

    /// Codage : 1, 2, 3 traits, puis rien. Sur un angle droit, le petit carré.
    func code(page: Int, corner: (CGPoint, CGVector, CGVector)?, edge: Side?) {
        func near(_ kind: MarkItem.Kind, _ p: CGPoint) -> Int? {
            marks.firstIndex { $0.page == page && $0.kind == kind && hypot($0.start.x - p.x, $0.start.y - p.y) < 4 }
        }
        let old = snapshot
        if let (p, u, v) = corner {
            if let index = near(.rightAngle, p) { marks.remove(at: index) } else {
                marks.append(MarkItem(page: page, rightAngleAt: p, u, v, width: strokeSize, ink: defaultInk))
            }
        } else if let edge {
            if let index = near(.ticks, edge.middle) {
                let count = marks[index].count ?? 1
                if count >= 3 { marks.remove(at: index) } else { marks[index].count = count + 1 }
            } else {
                marks.append(MarkItem(page: page, ticksOn: edge, width: strokeSize, ink: defaultInk))
            }
        }
        remember(old)
        refresh()
    }

    // MARK: Étiquettes, images

    func chooseStamp(_ text: String) {
        choose(.stamp)
        stamp = text
    }

    /// Centrée sur le clic : au-dessus d'un mot, dans une case, où l'on veut.
    func placeStamp(page: Int, at point: CGPoint, pageWidth: CGFloat) {
        var item = TextItem(page: page, x: 0, baseline: point.y + defaultSize * 0.35, text: stamp, size: defaultSize, ink: defaultInk)
        let width = item.frame(pageWidth: 2000).width
        item.x = min(max(point.x - width / 2, 0), pageWidth - width - TextLayout.pageMargin)
        let old = snapshot
        items.append(item)
        remember(old)
        refresh()
    }

    func chooseImage() {
        choose(.write)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Ajouter"
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) { addImage(data) }
    }

    func addImage(_ data: Data) {
        guard let picture = Pictures.prepare(data) else { notice = "Cette image ne s'ouvre pas."; return }
        let spot = canvas?.visibleCenter() ?? (page: 0, point: CGPoint(x: 200, y: 200))
        guard let limit = pdf.page(at: spot.page)?.displaySize else { return }
        let width = min(picture.size.width / 2, limit.width * 0.45)
        let height = min(width * picture.size.height / picture.size.width, limit.height * 0.6)
        let size = CGSize(width: height * picture.size.width / picture.size.height, height: height)
        let origin = CGPoint(x: min(max(spot.point.x - size.width / 2, 0), limit.width - size.width),
                             y: min(max(spot.point.y - size.height / 2, 0), limit.height - size.height))
        choose(.write)
        let mark = MarkItem(page: spot.page, image: picture.data, frame: CGRect(origin: origin, size: size))
        add(mark)
        select(mark.id)
    }

    // MARK: Pages

    var pageCount: Int { pages.count }
    /// La dernière action annulable concerne-t-elle les pages ?
    var canUndoPages: Bool { undoStack.last.map { $0.pages != pages } ?? false }

    /// Pivoter ou nettoyer une page déjà remplie décalerait les réponses.
    func canTransform(_ index: Int) -> Bool {
        !isCleaning && !items.contains { $0.page == index } && !marks.contains { $0.page == index } && !maths.contains { $0.page == index }
    }
    func isCleaned(_ index: Int) -> Bool { pages.indices.contains(index) && pages[index].cleaned != nil }
    func canClean(_ index: Int) -> Bool { canTransform(index) && pages.indices.contains(index) && pages[index].sheet == nil }

    /// Seul chemin pour changer les pages : chaque réponse suit la sienne, et tout s'annule.
    private func changePages(_ new: [PageSource], showing id: String?) {
        guard !new.isEmpty, new != pages else { return }
        endEditing()
        let old = snapshot
        let places = pages.map { page in new.firstIndex { $0.id == page.id } }
        items = items.compactMap { item in places[item.page].map { var item = item; item.page = $0; return item } }
        marks = marks.compactMap { mark in places[mark.page].map { var mark = mark; mark.page = $0; return mark } }
        maths = maths.compactMap { math in places[math.page].map { var math = math; math.page = $0; return math } }
        pages = new
        remember(old)
        rebuild(showing: new.firstIndex { $0.id == id } ?? visiblePage)
    }

    func movePage(_ from: Int, to: Int) {
        guard pages.indices.contains(from), pages.indices.contains(to) else { return }
        var new = pages
        let page = new.remove(at: from)
        new.insert(page, at: to)
        changePages(new, showing: page.id)
    }

    func removePage(_ index: Int) {
        guard pageCount > 1, pages.indices.contains(index) else { return }
        var new = pages
        new.remove(at: index)
        changePages(new, showing: new[min(index, new.count - 1)].id)
    }

    func addSheet(_ kind: SheetKind) {
        let page = PageSource(sheet: kind)
        changePages(pages + [page], showing: page.id)
    }

    func addFiles(_ urls: [URL]) {
        let files = urls.compactMap { try? Data(contentsOf: $0) }
        guard files.count == urls.count else { notice = FicheError.unreadable.errorDescription; return }
        addPages(files)
    }

    func addPages(_ files: [Data]) {
        do {
            let new = try store.addPages(files, to: fiche)
            notice = nil
            changePages(pages + new, showing: new.first?.id)
        } catch { notice = error.localizedDescription }
    }

    func rotatePage(_ index: Int) {
        guard pages.indices.contains(index), canTransform(index) else { return }
        var new = pages
        new[index].turns = (new[index].turns + 1) % 4
        changePages(new, showing: new[index].id)
    }

    /// Nettoie la page, ou revient à l'original.
    func toggleCleaning(_ index: Int) {
        guard canClean(index) else { return }
        let source = pages[index]
        if source.cleaned != nil {
            var new = pages
            new[index].cleaned = nil
            changePages(new, showing: source.id)
            return
        }
        // Le document doit rester en mémoire tant qu'on dessine sa page.
        guard let document = PDFDocument(url: fiche.url.appendingPathComponent(source.file)), let page = document.page(at: source.index) else { return }
        isCleaning = true
        let name = "propre-\(UUID().uuidString).pdf", url = fiche.url.appendingPathComponent(name)
        Task {
            let isDone = await Task.detached { () -> Bool in
                defer { withExtendedLifetime(document) {} }
                guard let data = PageCleaner.clean(page) else { return false }
                return (try? data.write(to: url, options: .atomic)) != nil
            }.value
            isCleaning = false
            guard isDone, let index = pages.firstIndex(where: { $0.id == source.id }), canTransform(index) else {
                notice = "La page n'a pas pu être nettoyée."
                return
            }
            var new = pages
            new[index].cleaned = name
            changePages(new, showing: source.id)
        }
    }

    private func rebuild(showing page: Int) {
        selectedID = nil
        fiche.content.pages = pages
        (fiche.content.rotations, fiche.content.extraPages, fiche.content.cleaned) = ([:], [], [])
        fiche.content.modified = .now
        saveNow()
        if let document = fiche.document() { pdf = document }
        startPage = min(max(page, 0), pageCount - 1)
        visiblePage = startPage
        revision += 1
    }

    func rename(_ title: String, subject: String?) {
        fiche.content.title = title
        fiche.content.subject = subject
        saveNow()
    }

    // MARK: Tracer

    func makeMark(page: Int, from a: CGPoint, to b: CGPoint, baseline: CGFloat?,
                  textHeight: CGFloat? = nil) -> MarkItem? {
        guard let kind = tool.kind else { return nil }
        if kind == .solid { return MarkItem(page: page, solid: solid, from: a, to: b, width: strokeSize, ink: defaultInk) }
        var mark = MarkItem(page: page, kind: kind, from: a, to: b, baseline: baseline,
                            width: kind == .highlight ? bandSize ?? 16 : strokeSize,
                            ink: kind == .highlight ? highlightInk : defaultInk)
        if kind == .highlight, let baseline, let textHeight {
            // Couvre les majuscules, les accents et les jambages, quelle que soit la taille du titre.
            if bandSize == nil { mark.width = textHeight * 1.3 + 4 }
            let y = baseline - textHeight * 0.35
            (mark.start.y, mark.end.y) = (y, y)
        }
        if kind == .strike, let baseline, let textHeight {
            let y = baseline - textHeight * 0.36
            (mark.start.y, mark.end.y) = (y, y)
        }
        return mark
    }

    func makePen(page: Int, points: [CGPoint]) -> MarkItem {
        MarkItem(page: page, pen: points, width: strokeSize, ink: defaultInk)
    }

    func add(_ mark: MarkItem) {
        let old = snapshot
        marks.append(mark)
        remember(old)
        if mark.kind == .angle || mark.kind == .solid { // il reste à régler le second côté
            selectedID = mark.id
        }
        refresh()
    }

    /// Gomme : l'historique attend la fin du geste.
    func eraseLive(_ id: UUID) {
        items.removeAll { $0.id == id }
        marks.removeAll { $0.id == id }
        maths.removeAll { $0.id == id }
        if editingMathID == id { editingMathID = nil }
        if selectedID == id { selectedID = nil }
        refresh()
    }

    // MARK: Modifier

    func setInk(_ ink: Ink) {
        if isHighlighting { highlightInk = ink } else { defaultInk = ink }
        change(text: { $0.ink = ink }, mark: { $0.ink = ink }, math: { $0.ink = ink })
    }

    func stepSize(_ direction: Int) {
        let sizes = sizes
        let index = sizes.lastIndex { $0 <= size } ?? 0
        let next = sizes[min(max(index + direction, 0), sizes.count - 1)]
        switch target {
        case nil: defaultSize = next
        case .highlight: bandSize = next
        default: strokeSize = next
        }
        change(text: { $0.size = next }, mark: { $0.width = next }, math: { $0.size = next })
    }

    /// Pendant un glissement : la position suit le geste, l'historique attend la fin.
    func moveLive(_ id: UUID, x: CGFloat, baseline: CGFloat) {
        update(id) { $0.x = x; $0.baseline = baseline }
        refresh()
    }

    func replaceLive(_ mark: MarkItem) {
        guard let index = marks.firstIndex(where: { $0.id == mark.id }) else { return }
        marks[index] = mark
        refresh()
    }

    func finishLive(from old: Snapshot) {
        if editingID == nil { remember(old) } else { scheduleSave() }
    }

    func nudge(dx: CGFloat, dy: CGFloat) {
        guard let page = (current?.page ?? currentMark?.page ?? currentMath?.page).flatMap(pdf.page(at:)) else { return }
        let limit = page.displaySize
        change(text: {
            $0.x = min(max($0.x + dx, 0), limit.width - 24)
            $0.baseline = min(max($0.baseline + dy, 8), limit.height - 2)
        }, mark: {
            $0.move(dx: min(max(dx, -$0.box.minX), limit.width - $0.box.maxX),
                    dy: min(max(dy, -$0.box.minY), limit.height - $0.box.maxY))
        }, math: {
            $0.x = min(max($0.x + dx, 0), limit.width - 24)
            $0.baseline = min(max($0.baseline + dy, 8), limit.height - 2)
        })
    }

    func duplicate() {
        endEditing()
        let old = snapshot
        if var copy = current {
            copy.id = UUID()
            copy.x += 14
            copy.baseline += copy.size * 1.5
            items.append(copy)
            selectedID = copy.id
        } else if var copy = currentMark {
            copy.id = UUID()
            copy.move(dx: 14, dy: 20)
            marks.append(copy)
            selectedID = copy.id
        } else if var copy = currentMath {
            copy.id = UUID()
            copy.x += 20
            copy.baseline += 20
            maths.append(copy)
            selectedID = copy.id
        } else { return }
        remember(old)
        refresh()
        canvas?.takeKeyboard()
    }

    func deleteCurrent() {
        guard let id = selectedID else { return }
        let old = editingID == nil ? snapshot : beforeEdit
        editingID = nil
        eraseLive(id)
        remember(old)
    }

    private func change(text: (inout TextItem) -> Void, mark: (inout MarkItem) -> Void,
                        math: (inout MathItem) -> Void) {
        let old = snapshot
        update(selectedID, text)
        if let index = marks.firstIndex(where: { $0.id == selectedID }) { mark(&marks[index]) }
        if let index = maths.firstIndex(where: { $0.id == selectedID }) { math(&maths[index]) }
        if editingID == nil { remember(old) }
        refresh()
        scheduleSave()
    }

    private func update(_ id: UUID?, _ body: (inout TextItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        body(&items[index])
    }

    // MARK: Annuler

    private func remember(_ old: Snapshot) {
        guard old != snapshot else { return }
        undoStack.append(old)
        redoStack = []
        scheduleSave()
    }

    func undo() {
        if editingID != nil {
            if textUndo.canUndo { textUndo.undo(); return }
            endEditing()
        }
        guard let old = undoStack.popLast() else { return }
        redoStack.append(snapshot)
        restore(old)
    }

    func redo() {
        if editingID != nil {
            textUndo.redo()
            return
        }
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot)
        restore(next)
    }

    private func restore(_ snapshot: Snapshot) {
        items = snapshot.items
        marks = snapshot.marks
        maths = snapshot.maths
        if snapshot.pages != pages {
            let shown = pages.indices.contains(visiblePage) ? pages[visiblePage].id : nil
            pages = snapshot.pages
            editingMathID = nil
            rebuild(showing: pages.firstIndex { $0.id == shown } ?? visiblePage)
            return
        }
        if !hasSelection { selectedID = nil }
        if currentMath == nil { editingMathID = nil }
        refresh()
        scheduleSave()
    }

    private func refresh() { canvas?.sync() }

    // MARK: Enregistrer

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    func saveNow() {
        saveTask?.cancel()
        let kept = items.filter { !$0.isBlank }
        let keptMaths = maths.filter { !$0.isBlank }
        if kept != fiche.content.items || marks != fiche.content.marks || keptMaths != fiche.content.maths { fiche.content.modified = .now }
        fiche.content.items = kept
        fiche.content.marks = marks
        fiche.content.maths = keptMaths
        fiche.content.ink = defaultInk
        fiche.content.size = defaultSize
        do { try store.save(fiche); saveFailed = false } catch { saveFailed = true }
    }

    func exportedPDF() -> Data? {
        endEditing()
        return PageRendering.flattenedPDF(document: pdf, items: items, marks: marks, maths: maths)
    }
}
