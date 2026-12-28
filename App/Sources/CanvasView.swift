import AppKit
import PDFKit
import PdfDysCore
import SwiftUI

struct Canvas: NSViewRepresentable {
    let model: FicheModel
    func makeNSView(context: Context) -> CanvasView { CanvasView(model: model) }
    func updateNSView(_ view: CanvasView, context: Context) {}
}

/// La table de travail : les pages défilent et zooment, la poignée garde une taille constante.
final class CanvasView: NSView {
    let model: FicheModel
    private let scroll = NSScrollView()
    private let pages = PagesView()
    private let grip = GripView()
    private let handles = (0..<30).map(HandleView.init(index:))
    private var pageViews: [PageView] = []
    private var itemViews: [UUID: ItemView] = [:]
    private var markViews: [UUID: MarkView] = [:]
    private var mathViews: [UUID: MathView] = [:]
    private var draftView: MarkView?
    private var referenceView: MarkView?
    /// Premier clic de « Relier » ou « Flèche », en attente du second.
    private var pending: (page: PageView, point: CGPoint)?
    private var didFit = false

    init(model: FicheModel) {
        self.model = model
        super.init(frame: .zero)
        let clip = CenteringClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.nsDesk
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.5
        scroll.maxMagnification = 3
        scroll.documentView = pages
        addSubview(scroll)
        addSubview(grip)
        for handle in handles { handle.canvas = self; addSubview(handle) }

        for index in 0..<model.pdf.pageCount {
            guard let page = model.pdf.page(at: index) else { continue }
            let view = PageView(page: page, index: index, canvas: self)
            pageViews.append(view)
            pages.addSubview(view)
        }
        layoutPages()

        pages.canvas = self
        grip.canvas = self
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(placeGrip),
                                               name: NSView.boundsDidChangeNotification, object: clip)
        model.canvas = self
        sync()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func layoutPages() {
        let width = (pageViews.map(\.frame.width).max() ?? 0) + 60
        var y: CGFloat = 20
        for view in pageViews {
            view.setFrameOrigin(CGPoint(x: (width - view.frame.width) / 2, y: y))
            y += view.frame.height + 20
        }
        pages.setFrameSize(CGSize(width: width, height: y + 90)) // place pour la barre
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        if !didFit, bounds.width > 100 {
            didFit = true
            scroll.magnification = min(1.7, max(0.5, bounds.width / pages.frame.width))
            pages.scroll(.zero)
            if model.startPage > 0 { show(page: model.startPage) }
        }
        placeGrip()
    }

    func show(page index: Int) {
        guard pageViews.indices.contains(index) else { return }
        pages.scroll(CGPoint(x: scroll.contentView.bounds.minX, y: pageViews[index].frame.minY - 20))
        model.visiblePage = index
    }

    private func updateVisiblePage() {
        let y = scroll.contentView.bounds.midY
        guard let index = pageViews.firstIndex(where: { $0.frame.maxY + 10 >= y }) ?? pageViews.indices.last,
              index != model.visiblePage else { return }
        model.visiblePage = index
    }

    /// Milieu de ce que l'élève voit.
    func visibleCenter() -> (page: Int, point: CGPoint) {
        let index = min(model.visiblePage, pageViews.count - 1), page = pageViews[index]
        let visible = pages.convert(scroll.contentView.bounds, to: page).intersection(page.bounds)
        return (index, visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY))
    }

    func zoom(by factor: CGFloat) {
        let focus = selectedView
            .map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: scroll.contentView) }
            ?? CGPoint(x: scroll.contentView.bounds.midX, y: scroll.contentView.bounds.midY)
        scroll.setMagnification(scroll.magnification * factor, centeredAt: focus)
        placeGrip()
    }

    /// Écrit une proposition dans le texte en cours.
    func fill(_ text: String) {
        guard let id = model.editingID else { return }
        itemViews[id]?.insert(text)
        model.endEditing()
    }

    func takeKeyboard() { window?.makeFirstResponder(pages) }

    // MARK: Synchronisation avec le modèle

    func sync() {
        let ids = Set(model.items.map(\.id))
        for (id, view) in itemViews where !ids.contains(id) {
            view.stopEditing()
            view.removeFromSuperview()
            itemViews[id] = nil
        }
        for item in model.items where pageViews.indices.contains(item.page) {
            let page = pageViews[item.page]
            let view = itemViews[item.id] ?? ItemView(item: item, page: page, canvas: self)
            if view.superview !== page { page.addSubview(view) }
            itemViews[item.id] = view
            view.show(item, selected: item.id == model.selectedID, editing: item.id == model.editingID)
        }
        let markIDs = Set(model.marks.map(\.id))
        for (id, view) in markViews where !markIDs.contains(id) {
            view.removeFromSuperview()
            markViews[id] = nil
        }
        for mark in model.marks where pageViews.indices.contains(mark.page) {
            let page = pageViews[mark.page]
            let view = markViews[mark.id] ?? MarkView(mark: mark, page: page.page)
            if view.superview == nil { page.layer(for: mark.kind).addSubview(view) }
            markViews[mark.id] = view
            view.show(mark)
        }
        let mathIDs = Set(model.maths.map(\.id))
        for (id, view) in mathViews where !mathIDs.contains(id) {
            view.removeFromSuperview()
            mathViews[id] = nil
        }
        for math in model.maths where pageViews.indices.contains(math.page) {
            let view = mathViews[math.id] ?? MathView(item: math, canvas: self)
            if view.superview == nil { pageViews[math.page].addSubview(view) }
            mathViews[math.id] = view
            view.show(math, selected: math.id == model.selectedID, editing: math.id == model.editingMathID)
        }
        if model.editingID == nil, model.editingMathID == nil, window?.firstResponder is NSTextView == false || model.selectedID != nil {
            takeKeyboard()
        }
        placeGrip()
    }

    @objc private func placeGrip() {
        if didFit { updateVisiblePage() }
        let points = model.currentMark?.handles ?? []
        for handle in handles { handle.isHidden = handle.index >= points.count }
        if let mark = model.currentMark {
            for handle in handles where handle.index < points.count {
                let p = pageViews[mark.page].convert(points[handle.index], to: self)
                handle.setFrameOrigin(CGPoint(x: p.x - HandleView.side / 2, y: p.y - HandleView.side / 2))
            }
        }
        guard let view = selectedView else { grip.isHidden = true; return }
        let frame = view.convert(view.bounds, to: self)
        grip.isHidden = !bounds.intersects(frame)
        // Sous le texte : la consigne et la ligne en cours restent lisibles.
        let isMark = model.currentMark != nil // laisse la place aux extrémités
        grip.frame = CGRect(origin: CGPoint(x: isMark ? frame.midX - GripView.size.width / 2 : frame.minX,
                                            y: frame.minY - (isMark ? 14 : 2) - GripView.size.height),
                            size: GripView.size)
    }

    private var selectedView: NSView? { model.selectedID.flatMap { itemViews[$0] ?? markViews[$0] ?? mathViews[$0] } }

    func toolChanged() {
        cancelPending()
        showReference()
        for page in pageViews { window?.invalidateCursorRects(for: page) }
        for item in itemViews.values { window?.invalidateCursorRects(for: item) }
        for item in mathViews.values { window?.invalidateCursorRects(for: item) }
        takeKeyboard()
    }

    func cancelPending() {
        pending = nil
        showDraft(nil, on: nil)
    }

    private func showDraft(_ mark: MarkItem?, on page: PageView?) {
        model.draftMeasure = mark?.measure
        guard let mark, let page else {
            draftView?.removeFromSuperview()
            draftView = nil
            return
        }
        if let draftView { draftView.show(mark); return }
        let view = MarkView(mark: mark, page: page.page)
        page.layer(for: mark.kind).addSubview(view)
        draftView = view
    }

    // MARK: Constructions

    /// Montre la droite, l'axe ou le centre désigné, sans l'écrire sur la fiche.
    func showReference() {
        referenceView?.removeFromSuperview()
        referenceView = nil
        guard let (page, symmetry) = model.reference, pageViews.indices.contains(page) else { return }
        let mark = switch symmetry {
        case let .axis(edge): MarkItem(page: page, kind: .line, start: edge.a, end: edge.b, width: 3, ink: .red)
        case let .center(c): MarkItem(page: page, kind: .point, start: c, end: c, width: 4, ink: .red)
        }
        let view = MarkView(mark: mark, page: pageViews[page].page)
        view.alphaValue = 0.55
        pageViews[page].layer(for: mark.kind).addSubview(view)
        referenceView = view
    }

    /// Côté désigné : d'un clic sur un tracé, ou en glissant le long d'un trait imprimé.
    private func pickEdge(on page: PageView, from start: NSEvent) -> Side? {
        guard let window else { return nil }
        let a = page.clamped(start.locationInWindow)
        var end: CGPoint?
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            let b = page.clamped(event.locationInWindow)
            guard end != nil || hypot(b.x - a.x, b.y - a.y) > 12 else { continue }
            end = b
            showDraft(MarkItem(page: page.index, kind: .segment, start: a, end: b, width: 2, ink: .red), on: page)
        }
        showDraft(nil, on: nil)
        if let end { return page.lineFinder?.printedLine(along: Side(a, end)) ?? Side(a, end) }
        return edges(on: page).filter { $0.distance(to: a) <= 7 }.min { $0.distance(to: a) < $1.distance(to: a) }
    }

    private func edges(on page: PageView) -> [Side] { model.marks.filter { $0.page == page.index }.flatMap(\.edges) }

    private func construct(on page: PageView, from event: NSEvent) {
        let point = page.clamped(event.locationInWindow), p = onGrid(point, page)
        model.select(nil)
        guard let reference = model.reference, reference.page == page.index else {
            if model.tool == .turn {
                model.reference = (page.index, .center(p))
            } else if let edge = pickEdge(on: page, from: event) {
                model.reference = (page.index, .axis(edge))
            }
            showReference()
            return
        }
        if model.tool == .perpendicular || model.tool == .parallel {
            // Un point pris sur la droite y est posé exactement.
            guard case let .axis(edge) = reference.symmetry else { return }
            let foot = edge.foot(of: p)
            model.buildLine(page: page.index, through: hypot(foot.x - p.x, foot.y - p.y) < 6 ? foot : p)
            return
        }
        let mark = model.marks.last { mark in
            guard mark.page == page.index, !mark.isBand, mark.isHit(by: point, tolerance: 6) else { return false }
            // L'axe lui-même ne se reproduit pas.
            if case let .axis(axis) = reference.symmetry, let own = mark.edges.first, mark.edges.count == 1 {
                return hypot(axis.foot(of: own.a).x - own.a.x, axis.foot(of: own.a).y - own.a.y) > 1
                    || hypot(axis.foot(of: own.b).x - own.b.x, axis.foot(of: own.b).y - own.b.y) > 1
            }
            return true
        }
        model.reflect(mark, page: page.index, at: p)
    }

    private func code(on page: PageView, from event: NSEvent) {
        let point = page.clamped(event.locationInWindow)
        model.select(nil)
        // Un sommet où deux côtés se coupent à angle droit.
        let ends = edges(on: page).flatMap { [($0.a, $0.unit), ($0.b, CGVector(dx: -$0.unit.dx, dy: -$0.unit.dy))] }
            .filter { hypot($0.0.x - point.x, $0.0.y - point.y) < 9 }
        for (i, first) in ends.enumerated() {
            for second in ends.dropFirst(i + 1) where abs(first.1.dx * second.1.dx + first.1.dy * second.1.dy) < 0.035 {
                while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type != .leftMouseUp {}
                model.code(page: page.index, corner: (first.0, first.1, second.1), edge: nil)
                return
            }
        }
        if let edge = pickEdge(on: page, from: event) { model.code(page: page.index, corner: nil, edge: edge) }
    }

    /// Polygone et courbe : un clic par point.
    private func addToPath(on page: PageView, from event: NSEvent) {
        let raw = page.clamped(event.locationInWindow), p = onGrid(raw, page)
        guard let path = model.openPath, path.page == page.index else {
            // Glisser un tracé le déplace ; cliquer sur un point déjà posé commence dessus.
            if p == raw, let id = grabbable(at: raw, on: page) {
                if !drag(id, from: event) { model.select(id) }
                return
            }
            model.select(nil)
            model.extendPath(page: page.index, to: p)
            return
        }
        if event.clickCount >= 2 { model.finishPath(); return }
        if path.kind == .polygon, (path.points?.count ?? 0) > 2, hypot(path.start.x - raw.x, path.start.y - raw.y) < 9 {
            model.closePath()
        } else {
            model.extendPath(page: page.index, to: nextPoint(of: path, raw: raw, snapped: p))
        }
        showDraft(nil, on: nil)
    }

    private func nextPoint(of path: MarkItem, raw: CGPoint, snapped: CGPoint) -> CGPoint {
        path.kind == .polygon && raw == snapped ? path.nextCorner(raw) : snapped
    }

    // MARK: Gestes

    func pressed(_ page: PageView, event: NSEvent) {
        let point = page.convert(event.locationInWindow, from: nil)
        switch model.tool {
        case .eraser: erase(on: page, from: event)
        case .write:
            guard let mark = model.marks.last(where: { $0.page == page.index && $0.isHit(by: point, tolerance: 5) }) else {
                // Repère et droite graduée : glisser les déplace, cliquer écrit dessus.
                let paper = model.maths.last { $0.page == page.index && !$0.isEditable && $0.frame.contains(point) }
                if let paper, drag(paper.id, from: event) { return }
                clickedPage(page, event: event)
                return
            }
            if drag(mark.id, from: event) { return }
            // Cliquer sur un mot surligné ou souligné sert à écrire ; le glisser le déplace.
            if mark.isBand { clickedPage(page, event: event) } else { model.select(mark.id) }
        case .place:
            let wanted = CGPoint(x: point.x, y: point.y + model.defaultSize * 0.35)
            let snapped = event.modifierFlags.contains(.option) ? nil : snap(wanted, on: page, distance: 11)
            let isOnBlank = snapped.map { page.lineFinder?.hasBlankLine(x: point.x, baseline: $0) ?? false } ?? false
            model.placeMath(page: page.index, x: point.x, baseline: wanted.y, snapped: snapped, isOnBlank: isOnBlank)
            if let id = model.selectedID, let view = mathViews[id] {
                // Rien ne doit rester caché sous la barre.
                let margin = 150 / scroll.magnification
                pages.scrollToVisible(view.convert(view.bounds, to: pages).insetBy(dx: 0, dy: -20)
                    .union(view.convert(view.bounds, to: pages).offsetBy(dx: 0, dy: margin)))
            }
        case .stamp:
            if let item = model.items.last(where: { $0.page == page.index
                && $0.frame(pageWidth: page.bounds.width).insetBy(dx: -2, dy: 0).contains(point) }) {
                if !drag(item.id, from: event) { model.select(item.id) }
                return
            }
            model.select(nil)
            model.placeStamp(page: page.index, at: point, pageWidth: page.bounds.width)
        case .polygon, .curve: addToPath(on: page, from: event)
        case .perpendicular, .parallel, .mirror, .turn: construct(on: page, from: event)
        case .code: code(on: page, from: event)
        case .pen:
            if let id = model.selectedID, object(at: point, on: page) == id { _ = drag(id, from: event); return }
            scribble(on: page, from: event)
        case .point:
            // On pose toujours un point, sauf si on attrape un point existant.
            if let mark = model.marks.last(where: { $0.page == page.index && $0.kind == .point && $0.isHit(by: point, tolerance: 3) }) {
                if !drag(mark.id, from: event) { model.select(mark.id) }
                return
            }
            model.select(nil)
            let p = onGrid(page.clamped(event.locationInWindow), page)
            if let mark = model.makeMark(page: page.index, from: p, to: p, baseline: nil) { model.add(mark) }
        default:
            // Le second clic de « Relier » termine toujours le trait, même sur un autre objet.
            guard pending == nil, let id = grabbable(at: point, on: page) else {
                trace(on: page, from: event)
                return
            }
            if drag(id, from: event) { return }
            if event.clickCount >= 2, model.items.contains(where: { $0.id == id }) {
                model.choose(.write)
                model.edit(id)
            } else {
                model.select(id)
            }
        }
    }

    /// Ce qu'un outil de tracé attrape au lieu de dessiner : l'objet déjà choisi, ou un trait existant.
    /// Un texte ou un surlignage non choisi se laisse tracer par-dessus (souligner un mot surligné, par exemple).
    private func grabbable(at point: CGPoint, on page: PageView) -> UUID? {
        guard let id = object(at: point, on: page) else { return nil }
        if id == model.selectedID { return id }
        guard let mark = model.marks.first(where: { $0.id == id }) else { return nil }
        return mark.kind != .highlight || model.tool == .highlight ? id : nil
    }

    private func scribble(on page: PageView, from start: NSEvent) {
        guard let window else { return }
        let first = page.clamped(start.locationInWindow)
        var points = [first]
        model.select(nil)
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            points.append(page.clamped(event.locationInWindow))
            showDraft(model.makePen(page: page.index, points: points), on: page)
        }
        showDraft(nil, on: nil)
        if points.count > 2 { model.add(model.makePen(page: page.index, points: points)) } else { model.select(object(at: first, on: page)) }
    }

    /// Sur un repère, les points et les tracés s'accrochent à la grille.
    private func onGrid(_ point: CGPoint, _ page: PageView) -> CGPoint {
        guard model.tool == .curve || Tool.geometry.contains(model.tool), model.tool != .solid else { return point }
        return magnet(point, page)
    }

    private func magnet(_ point: CGPoint, _ page: PageView, excluding id: UUID? = nil) -> CGPoint {
        // D'abord les points et les extrémités déjà tracés : les triangles se ferment tout seuls.
        let anchors = model.marks.filter { $0.page == page.index && $0.id != id }.flatMap(\.anchors)
        if let near = anchors.min(by: { hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y) }),
           hypot(near.x - point.x, near.y - point.y) <= 7 { return near }
        return model.maths.lazy.filter { $0.page == page.index }.compactMap { $0.gridPoint(near: point, distance: 6) }.first ?? point
    }

    private func object(at point: CGPoint, on page: PageView) -> UUID? {
        model.items.last { $0.page == page.index
            && $0.frame(pageWidth: page.bounds.width).insetBy(dx: -5, dy: -2).contains(point) }?.id
            ?? model.marks.last { $0.page == page.index && $0.kind != .highlight && $0.isHit(by: point, tolerance: 6) }?.id
            ?? model.maths.last { $0.page == page.index && ($0.isEditable || model.tool == .eraser)
                && $0.frame.insetBy(dx: -3, dy: -3).contains(point) }?.id
            ?? model.marks.last { $0.page == page.index && $0.isHit(by: point, tolerance: 6) }?.id
    }

    private func erase(on page: PageView, from start: NSEvent) {
        let old = model.snapshot
        var event = start
        while true {
            if let id = object(at: page.convert(event.locationInWindow, from: nil), on: page) { model.eraseLive(id) }
            guard event.type != .leftMouseUp,
                  let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { break }
            event = next
        }
        model.finishLive(from: old)
    }

    private func trace(on page: PageView, from start: NSEvent) {
        guard let window, let kind = model.tool.kind else { return }
        model.select(nil)
        let a = onGrid(page.clamped(start.locationInWindow), page)
        // Le geste passe au milieu des lettres, sauf pour souligner où il passe dessous.
        let baseline = start.modifierFlags.contains(.option) || kind.joinsTwoPoints ? nil
            : page.lineFinder?.baseline(near: CGPoint(x: a.x, y: a.y + (kind == .underline ? -2 : 4)), maxDistance: 9)
        var mark: MarkItem?
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            guard mark != nil || hypot(event.locationInWindow.x - start.locationInWindow.x,
                                       event.locationInWindow.y - start.locationInWindow.y) > 5 else { continue }
            if mark == nil { cancelPending() }
            let b = onGrid(page.clamped(event.locationInWindow), page)
            let height = kind == .highlight || kind == .strike ? baseline.flatMap {
                page.lineFinder?.textHeight(baseline: $0, from: min(a.x, b.x), to: max(a.x, b.x))
            } : nil
            mark = model.makeMark(page: page.index, from: a, to: b, baseline: baseline, textHeight: height)
            showDraft(mark, on: page)
        }
        if let mark {
            showDraft(nil, on: nil)
            model.add(mark)
        } else if kind == .solid {
            // Un simple clic pose un solide de 4 cm.
            model.makeMark(page: page.index, from: a, to: CGPoint(x: a.x + 113, y: a.y + 113), baseline: nil).map(model.add)
        } else if kind.joinsTwoPoints {
            if let pending, pending.page === page {
                let mark = model.makeMark(page: page.index, from: pending.point, to: a, baseline: nil)
                cancelPending()
                if let mark { model.add(mark) }
            } else if let id = object(at: a, on: page) {
                cancelPending()
                model.select(id)
            } else {
                cancelPending()
                pending = (page, a)
                showDraft(model.makeMark(page: page.index, from: a, to: a, baseline: nil), on: page)
            }
        } else {
            model.select(object(at: a, on: page))
        }
    }

    func hovered(_ page: PageView, event: NSEvent) {
        if var path = model.openPath, path.page == page.index {
            let raw = page.clamped(event.locationInWindow), p = onGrid(raw, page)
            NSCursor.crosshair.set()
            if path.kind == .polygon, (path.points?.count ?? 0) > 2, hypot(path.start.x - raw.x, path.start.y - raw.y) < 9 {
                path.isClosed = true
            } else {
                path.append(nextPoint(of: path, raw: raw, snapped: p))
            }
            showDraft(path, on: page)
            return
        }
        guard let pending, pending.page === page else {
            // La main annonce qu'on va attraper, pas dessiner.
            let point = page.convert(event.locationInWindow, from: nil)
            switch model.tool {
            case .eraser: break
            case .write:
                let onStroke = model.marks.contains { $0.page == page.index && !$0.isBand && $0.isHit(by: point, tolerance: 5) }
                if page.hitTest(page.superview!.convert(event.locationInWindow, from: nil)) === page {
                    (onStroke ? NSCursor.openHand : .iBeam).set()
                }
            default: (grabbable(at: point, on: page) == nil ? NSCursor.crosshair : .openHand).set()
            }
            return
        }
        showDraft(model.makeMark(page: page.index, from: pending.point, to: onGrid(page.clamped(event.locationInWindow), page),
                                 baseline: nil), on: page)
    }

    func dragHandle(_ index: Int, from start: NSEvent) {
        guard let window, var mark = model.currentMark else { return }
        let page = pageViews[mark.page]
        let old = model.snapshot
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            let p = page.clamped(event.locationInWindow)
            mark.moveHandle(index, to: [.polygon, .curve, .line, .ray].contains(mark.kind) ? magnet(p, page, excluding: mark.id) : p)
            model.replaceLive(mark)
        }
        model.finishLive(from: old)
    }

    private func dragMark(_ mark: MarkItem, from start: NSEvent) -> Bool {
        guard let window else { return false }
        let page = pageViews[mark.page]
        let origin = page.convert(start.locationInWindow, from: nil)
        let old = model.snapshot
        var moved = false
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            guard moved || hypot(event.locationInWindow.x - start.locationInWindow.x,
                                 event.locationInWindow.y - start.locationInWindow.y) > 5 else { continue }
            if !moved { moved = true; model.select(mark.id); NSCursor.closedHand.push() }
            let p = page.convert(event.locationInWindow, from: nil)
            var next = mark
            next.move(dx: min(max(p.x - origin.x, -mark.box.minX), page.bounds.width - mark.box.maxX),
                      dy: min(max(p.y - origin.y, -mark.box.minY), page.bounds.height - mark.box.maxY))
            if mark.isBand, !event.modifierFlags.contains(.option) {
                let offset = mark.kind == .highlight ? -(mark.width - 4) / 1.3 * 0.35 : MarkItem.offset(of: mark.kind)
                let wanted = CGPoint(x: next.start.x + 2, y: next.start.y - offset)
                if let baseline = page.lineFinder?.baseline(near: wanted, maxDistance: 5) {
                    next.move(dx: 0, dy: baseline - wanted.y)
                }
            }
            model.replaceLive(next)
        }
        if moved { NSCursor.pop(); model.finishLive(from: old) }
        return moved
    }

    private func dragMath(_ item: MathItem, from start: NSEvent) -> Bool {
        guard let window else { return false }
        let page = pageViews[item.page]
        let origin = page.convert(start.locationInWindow, from: nil)
        let old = model.snapshot, frame = item.frame
        var moved = false
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            guard moved || hypot(event.locationInWindow.x - start.locationInWindow.x,
                                 event.locationInWindow.y - start.locationInWindow.y) > 5 else { continue }
            if !moved { moved = true; model.select(item.id); NSCursor.closedHand.push() }
            let p = page.convert(event.locationInWindow, from: nil)
            var next = item
            next.x += min(max(p.x - origin.x, -frame.minX), max(0, page.bounds.width - frame.maxX))
            next.baseline += min(max(p.y - origin.y, -frame.minY), max(0, page.bounds.height - frame.maxY))
            if item.kind == .expression, !event.modifierFlags.contains(.option) {
                next.baseline = snap(CGPoint(x: next.x, y: next.baseline), on: page, distance: 6, excluding: item.id) ?? next.baseline
            }
            model.replaceLive(next)
        }
        if moved { NSCursor.pop(); model.finishLive(from: old) }
        return moved
    }

    func insertSymbol(_ text: String) {
        if let id = model.editingID { itemViews[id]?.insertAtCaret(text) }
        if let id = model.editingMathID { mathViews[id]?.insert(text) }
    }

    func insertPart(_ kind: MathPart.Kind) {
        if let id = model.editingMathID { mathViews[id]?.insertPart(kind) }
    }

    func clickedPage(_ page: PageView, event: NSEvent) {
        let point = page.convert(event.locationInWindow, from: nil)
        let size = model.defaultSize
        // On clique au milieu des lettres : la ligne visée est un peu plus bas.
        let wanted = CGPoint(x: point.x, y: point.y + size * 0.35)
        let snapped = event.modifierFlags.contains(.option) ? nil : snap(wanted, on: page, distance: 11)
        model.startText(page: page.index,
                        x: min(max(point.x, 2), page.bounds.width - 32),
                        baseline: snapped ?? wanted.y)
    }

    func clickedUnderGrip(_ event: NSEvent) {
        for page in pageViews where page.bounds.contains(page.convert(event.locationInWindow, from: nil)) {
            if model.tool == .write { clickedPage(page, event: event) }
        }
    }

    private func snap(_ point: CGPoint, on page: PageView, distance: CGFloat, excluding id: UUID? = nil) -> CGFloat? {
        let printed = page.lineFinder?.baseline(near: point, maxDistance: distance)
        let own = model.items
            .filter { $0.page == page.index && $0.id != id && !$0.isBlank && abs($0.x - point.x) < 300 }
            .map(\.baseline)
            + model.maths.filter { $0.page == page.index && $0.id != id && $0.kind == .expression && abs($0.x - point.x) < 300 }.map(\.baseline)
        let near = own.filter { abs($0 - point.y) <= distance }
        return ([printed].compactMap { $0 } + near).min { abs($0 - point.y) < abs($1 - point.y) }
    }

    /// Suit la souris jusqu'au relâchement. Renvoie `false` si c'était un simple clic.
    @discardableResult
    func drag(_ id: UUID, from start: NSEvent) -> Bool {
        if let mark = model.marks.first(where: { $0.id == id }) { return dragMark(mark, from: start) }
        if let math = model.maths.first(where: { $0.id == id }) { return dragMath(math, from: start) }
        guard let window, let item = model.items.first(where: { $0.id == id }) else { return false }
        let page = pageViews[item.page]
        let origin = page.convert(start.locationInWindow, from: nil)
        let old = model.snapshot
        let width = item.frame(pageWidth: page.bounds.width).width
        var moved = false
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            let d = CGPoint(x: event.locationInWindow.x - start.locationInWindow.x,
                            y: event.locationInWindow.y - start.locationInWindow.y)
            // Un clic qui tremble reste un clic.
            guard moved || hypot(d.x, d.y) > 5 else { continue }
            if !moved { moved = true; model.select(id); NSCursor.closedHand.push() }
            let p = page.convert(event.locationInWindow, from: nil)
            let maxX = max(0, page.bounds.width - width - TextLayout.pageMargin)
            let x = min(max(item.x + p.x - origin.x, 0), maxX)
            let y = min(max(item.baseline + p.y - origin.y, 8), page.bounds.height - 2)
            let snapped = event.modifierFlags.contains(.option) ? nil
                : snap(CGPoint(x: x, y: y), on: page, distance: 6, excluding: id)
            page.showGuide(at: snapped, x: x, width: width)
            model.moveLive(id, x: x, baseline: snapped ?? y)
        }
        page.showGuide(at: nil, x: 0, width: 0)
        if moved { NSCursor.pop(); model.finishLive(from: old) }
        return moved
    }
}

private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        if let doc = documentView, doc.frame.width < rect.width {
            rect.origin.x = (doc.frame.width - rect.width) / 2
        }
        return rect
    }
}

final class PagesView: NSView {
    weak var canvas: CanvasView?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) { canvas?.model.select(nil) }

    /// Cmd+V : colle une image ou un texte au milieu de ce qu'on voit.
    @objc func paste(_ sender: Any?) {
        guard let canvas else { return }
        let board = NSPasteboard.general
        if let text = board.string(forType: .string), !text.isEmpty {
            let spot = canvas.visibleCenter()
            canvas.model.startText(page: spot.page, x: max(20, spot.point.x - 120), baseline: spot.point.y)
            canvas.insertSymbol(text)
        } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
            canvas.model.addImage(data)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Échap : retour à l'état neutre
            canvas?.model.choose(.write)
            return
        }
        if [36, 76].contains(event.keyCode), canvas?.model.openPath != nil { canvas?.model.finishPath(); return }
        guard let model = canvas?.model, let id = model.selectedID else { return super.keyDown(with: event) }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 123: model.nudge(dx: -step, dy: 0)
        case 124: model.nudge(dx: step, dy: 0)
        case 125: model.nudge(dx: 0, dy: step)
        case 126: model.nudge(dx: 0, dy: -step)
        case 51, 117: model.deleteCurrent()
        case 36, 76:
            if let math = model.currentMath { if math.isEditable { model.editMath(id) } } else { model.edit(id) }
        default: super.keyDown(with: event)
        }
    }
}

final class PageView: NSView {
    let page: PDFPage
    let index: Int
    private weak var canvas: CanvasView?
    private let guide = NSView()
    private let highlights = LayerView()
    private let strokes = LayerView()
    private(set) lazy var lineFinder = LineFinder(page: page)

    init(page: PDFPage, index: Int, canvas: CanvasView) {
        self.page = page
        self.index = index
        self.canvas = canvas
        super.init(frame: CGRect(origin: .zero, size: page.displaySize))
        wantsLayer = true
        shadow = NSShadow()
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 7
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        guide.wantsLayer = true
        guide.layer?.backgroundColor = Ink.blue.color.withAlphaComponent(0.45).cgColor
        guide.isHidden = true
        for view in [highlights, strokes] { view.frame = bounds; addSubview(view) }
        addSubview(guide)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityLabel("Page \(index + 1)")
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
    }

    func layer(for kind: MarkItem.Kind) -> NSView { kind == .highlight ? highlights : strokes }

    func clamped(_ locationInWindow: CGPoint) -> CGPoint {
        let p = convert(locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: canvas?.model.tool == .write ? .iBeam : .crosshair)
    }
    override func mouseDown(with event: NSEvent) { canvas?.pressed(self, event: event) }
    override func mouseMoved(with event: NSEvent) { canvas?.hovered(self, event: event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func showGuide(at y: CGFloat?, x: CGFloat, width: CGFloat) {
        guide.isHidden = y == nil
        if let y { guide.frame = CGRect(x: x - 40, y: y + 1, width: width + 80, height: 1) }
    }
}

/// Un texte posé sur la page : dessiné au repos, éditable pendant la frappe.
final class ItemView: NSView, NSTextViewDelegate {
    private static let pad = CGSize(width: 9, height: 4) // marge d'attrape

    private var item: TextItem
    private let pageWidth: CGFloat
    private weak var canvas: CanvasView?
    private var selected = false
    private var editor: NSTextView?

    init(item: TextItem, page: PageView, canvas: CanvasView) {
        self.item = item
        self.canvas = canvas
        pageWidth = page.bounds.width
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    // Avec un autre outil que « Écrire », le geste traverse le texte et revient à la page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        canvas?.model.tool == .write ? super.hitTest(point) : nil
    }

    func show(_ item: TextItem, selected: Bool, editing: Bool) {
        let restyled = item.size != self.item.size || item.ink != self.item.ink
        self.item = item
        self.selected = selected
        var frame = item.frame(pageWidth: pageWidth)
        if editing { frame.size.width = max(frame.width + 4, 40) }
        self.frame = frame.insetBy(dx: -Self.pad.width, dy: -Self.pad.height)
        setAccessibilityLabel("Réponse : \(item.text)")
        if editing {
            if editor == nil { startEditing() } else if restyled { styleEditor() }
            layoutEditor()
        } else {
            stopEditing()
        }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if selected {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
            Ink.blue.color.withAlphaComponent(editor == nil ? 0.10 : 0.05).setFill()
            path.fill()
            Ink.blue.color.withAlphaComponent(editor == nil ? 0.8 : 0.35).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        if editor == nil {
            TextLayout(item: item, pageWidth: pageWidth).draw(at: CGPoint(x: Self.pad.width, y: Self.pad.height))
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        guard canvas?.model.tool == .write else { return }
        addCursorRect(bounds, cursor: editor == nil ? .openHand : .iBeam)
    }

    override func mouseDown(with event: NSEvent) {
        guard let canvas else { return }
        if editor != nil { canvas.drag(item.id, from: event); return } // bord du cadre
        if event.clickCount >= 2 { canvas.model.edit(item.id); return }
        if !canvas.drag(item.id, from: event) { canvas.model.select(item.id) }
    }

    // MARK: Édition

    private func startEditing() {
        let storage = NSTextStorage(string: item.text)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        let view = NSTextView(frame: .zero, textContainer: container)
        view.textContainerInset = .zero
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        // Ni correction ni prédiction : l'élève écrit exactement ce qu'il tape.
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        view.inlinePredictionType = .no
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.delegate = self
        editor = view
        styleEditor()
        addSubview(view)
        window?.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: (item.text as NSString).length, length: 0))
    }

    func insertAtCaret(_ text: String) {
        guard let editor else { return }
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    func insert(_ text: String) {
        guard let editor else { return }
        editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    }

    private func styleEditor() {
        guard let editor, let storage = editor.textStorage else { return }
        let attributes = TextLayout.attributes(size: item.size, ink: item.ink)
        storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        editor.typingAttributes = attributes
        editor.insertionPointColor = item.ink.color
    }

    private func layoutEditor() {
        guard let editor else { return }
        editor.textContainer?.size = CGSize(width: TextLayout.maxWidth(x: item.x, pageWidth: pageWidth),
                                            height: .greatestFiniteMagnitude)
        editor.frame = bounds.insetBy(dx: Self.pad.width, dy: Self.pad.height)
    }

    func stopEditing() {
        guard let view = editor else { return }
        editor = nil
        view.delegate = nil
        view.removeFromSuperview()
    }

    func textDidChange(_ notification: Notification) {
        guard let editor, let model = canvas?.model else { return }
        model.type(editor.string)
    }

    func textDidEndEditing(_ notification: Notification) {
        if editor != nil, canvas?.model.editingID == item.id { canvas?.model.endEditing() }
    }

    func undoManager(for view: NSTextView) -> UndoManager? { canvas?.model.textUndo }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        canvas?.model.endEditing()
        return true
    }
}

/// Poignée pour déplacer le texte, y compris pendant la frappe.
final class GripView: NSView {
    static let size = CGSize(width: 44, height: 32)
    weak var canvas: CanvasView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        toolTip = "Déplacer"
        setAccessibilityLabel("Déplacer")
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = CGRect(x: 4, y: 1, width: 36, height: 22)
        Ink.blue.color.setFill()
        NSBezierPath(roundedRect: shape, xRadius: 7, yRadius: 7).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            .applying(.init(paletteColors: [.white]))
        guard let icon = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right",
                                 accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        icon.draw(in: CGRect(x: shape.midX - icon.size.width / 2, y: shape.midY - icon.size.height / 2,
                             width: icon.size.width, height: icon.size.height),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let canvas, let id = canvas.model.selectedID else { return }
        // Simple clic : l'élève visait la feuille en dessous, pas la poignée.
        if !canvas.drag(id, from: event) { canvas.clickedUnderGrip(event) }
    }
}
