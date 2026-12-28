import AppKit

/// Solides du collège, en perspective cavalière : arêtes cachées en pointillés.
public enum Solid: String, Codable, CaseIterable, Sendable {
    case cube, cuboid, prism, pyramid, cylinder, cone, ball

    public var label: String {
        switch self {
        case .cube: "Cube"
        case .cuboid: "Pavé droit"
        case .prism: "Prisme"
        case .pyramid: "Pyramide"
        case .cylinder: "Cylindre"
        case .cone: "Cône"
        case .ball: "Boule"
        }
    }

    var isSquare: Bool { self == .cube || self == .ball }
    /// Part du cadre prise par la fuite : l'arête fuyante vaut la moitié de l'arête, à 45°.
    static let depth: CGFloat = 0.3536 / 1.3536

    public func paths(in r: CGRect) -> (visible: CGPath, hidden: CGPath) {
        let visible = CGMutablePath(), hidden = CGMutablePath()
        func join(_ path: CGMutablePath, _ points: CGPoint...) { path.addLines(between: points) }
        /// Arc d'ellipse ; y vers le bas : de 0 à π, c'est la moitié avant.
        func arc(_ path: CGMutablePath, _ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ from: CGFloat, _ to: CGFloat) {
            path.addLines(between: (0...40).map { i in
                let t = from + (to - from) * CGFloat(i) / 40
                return CGPoint(x: c.x + rx * cos(t), y: c.y + ry * sin(t))
            })
        }
        let d = min(r.width, r.height) * Self.depth, w = r.width - d
        switch self {
        case .cube, .cuboid:
            let a = CGPoint(x: r.minX, y: r.maxY), b = CGPoint(x: r.minX + w, y: r.maxY)
            let c = CGPoint(x: r.minX + w, y: r.minY + d), e = CGPoint(x: r.minX, y: r.minY + d)
            let a2 = CGPoint(x: a.x + d, y: a.y - d), b2 = CGPoint(x: b.x + d, y: b.y - d)
            let c2 = CGPoint(x: c.x + d, y: c.y - d), e2 = CGPoint(x: e.x + d, y: e.y - d)
            join(visible, a, b, c, e, a); join(visible, e, e2, c2, b2, b); join(visible, c, c2)
            join(hidden, a, a2, b2); join(hidden, a2, e2)
        case .prism:
            let a = CGPoint(x: r.minX, y: r.maxY), b = CGPoint(x: r.minX + w, y: r.maxY), c = CGPoint(x: r.minX + w / 2, y: r.minY + d)
            let a2 = CGPoint(x: a.x + d, y: a.y - d), b2 = CGPoint(x: b.x + d, y: b.y - d), c2 = CGPoint(x: c.x + d, y: c.y - d)
            join(visible, a, b, c, a); join(visible, c, c2, b2, b)
            join(hidden, a, a2, b2); join(hidden, a2, c2)
        case .pyramid:
            let d = r.width * Self.depth
            let a = CGPoint(x: r.minX, y: r.maxY), b = CGPoint(x: r.maxX - d, y: r.maxY), c = CGPoint(x: r.maxX, y: r.maxY - min(d, r.height / 2))
            let e = CGPoint(x: r.minX + d, y: c.y), top = CGPoint(x: r.midX, y: r.minY)
            join(visible, a, b, c, top, a); join(visible, b, top)
            join(hidden, a, e, c); join(hidden, e, top)
        case .cylinder:
            let rx = r.width / 2, ry = min(rx * 0.3, r.height / 4)
            arc(visible, CGPoint(x: r.midX, y: r.minY + ry), rx, ry, 0, 2 * .pi)
            arc(visible, CGPoint(x: r.midX, y: r.maxY - ry), rx, ry, 0, .pi)
            arc(hidden, CGPoint(x: r.midX, y: r.maxY - ry), rx, ry, .pi, 2 * .pi)
            join(visible, CGPoint(x: r.minX, y: r.minY + ry), CGPoint(x: r.minX, y: r.maxY - ry))
            join(visible, CGPoint(x: r.maxX, y: r.minY + ry), CGPoint(x: r.maxX, y: r.maxY - ry))
        case .cone:
            let rx = r.width / 2, ry = min(rx * 0.3, r.height / 4), c = CGPoint(x: r.midX, y: r.maxY - ry)
            let t = asin(min(1, ry / max(r.height - ry, 1))) // les côtés touchent l'ellipse sans la couper
            arc(visible, c, rx, ry, -t, .pi + t)
            arc(hidden, c, rx, ry, .pi + t, 2 * .pi - t)
            join(visible, CGPoint(x: c.x - rx * cos(t), y: c.y - ry * sin(t)), CGPoint(x: r.midX, y: r.minY),
                 CGPoint(x: c.x + rx * cos(t), y: c.y - ry * sin(t)))
        case .ball:
            let c = CGPoint(x: r.midX, y: r.midY), rx = r.width / 2, ry = r.height / 2
            arc(visible, c, rx, ry, 0, 2 * .pi)
            arc(visible, c, rx, ry * 0.3, 0, .pi)
            arc(hidden, c, rx, ry * 0.3, .pi, 2 * .pi)
        }
        return (visible, hidden)
    }
}

/// Un côté de figure : segment, droite, côté de polygone…
public struct Side: Equatable, Sendable {
    public var a: CGPoint, b: CGPoint
    public init(_ a: CGPoint, _ b: CGPoint) { (self.a, self.b) = (a, b) }

    public var length: CGFloat { hypot(b.x - a.x, b.y - a.y) }
    public var middle: CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    public var unit: CGVector { CGVector(dx: (b.x - a.x) / max(length, 0.001), dy: (b.y - a.y) / max(length, 0.001)) }
    public var normal: CGVector { CGVector(dx: -unit.dy, dy: unit.dx) }

    public func distance(to p: CGPoint) -> CGFloat {
        let t = min(max((p.x - a.x) * unit.dx + (p.y - a.y) * unit.dy, 0), length)
        return hypot(p.x - a.x - t * unit.dx, p.y - a.y - t * unit.dy)
    }
    /// Pied de la perpendiculaire à la droite qui porte ce côté.
    public func foot(of p: CGPoint) -> CGPoint {
        let t = (p.x - a.x) * unit.dx + (p.y - a.y) * unit.dy
        return CGPoint(x: a.x + t * unit.dx, y: a.y + t * unit.dy)
    }
}

/// Symétrie choisie par l'élève.
public enum Symmetry: Equatable, Sendable {
    case axis(Side), center(CGPoint)

    public func image(of p: CGPoint) -> CGPoint {
        let m = switch self { case let .axis(edge): edge.foot(of: p); case let .center(c): c }
        return CGPoint(x: 2 * m.x - p.x, y: 2 * m.y - p.y)
    }

    /// Un cadre droit reste droit.
    private var keepsUpright: Bool {
        guard case let .axis(edge) = self else { return true }
        return min(abs(edge.unit.dx), abs(edge.unit.dy)) < 0.001
    }

    /// Image d'un tracé. `nil` pour une image collée ou un solide, qui ne se retournent pas.
    public func image(of mark: MarkItem) -> MarkItem? {
        var copy = mark
        copy.id = UUID()
        switch mark.kind {
        case .image, .solid, .highlight, .underline, .strike: return nil
        case .rectangle where !keepsUpright:
            let r = mark.box
            copy = MarkItem(page: mark.page, path: .polygon, points: [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                                                                     CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map(image(of:)), width: mark.width, ink: mark.ink)
            copy.isClosed = true
            return copy
        case .ellipse where !keepsUpright:
            let r = mark.box
            let points = (0...72).map { i in
                let t = CGFloat(i) * .pi / 36
                return image(of: CGPoint(x: r.midX + r.width / 2 * cos(t), y: r.midY + r.height / 2 * sin(t)))
            }
            return MarkItem(page: mark.page, path: .pen, points: points, width: mark.width, ink: mark.ink)
        case .curve:
            // L'image d'une courbe n'est plus forcément celle d'une fonction.
            return MarkItem(page: mark.page, path: .pen, points: mark.curvePoints(step: 3).map(image(of:)), width: mark.width, ink: mark.ink)
        default:
            copy.start = image(of: mark.start)
            copy.end = image(of: mark.end)
            copy.third = mark.third.map(image(of:))
            copy.points = mark.points?.map(image(of:))
            return copy
        }
    }
}

extension MarkItem {
    /// Tracé fait point par point.
    public init(page: Int, path kind: Kind, points: [CGPoint], width: CGFloat, ink: Ink) {
        self.init(page: page, kind: kind, start: points.first ?? .zero, end: points.last ?? .zero, width: width, ink: ink)
        self.points = points
    }

    public init(page: Int, solid: Solid, from a: CGPoint, to b: CGPoint, width: CGFloat, ink: Ink) {
        self.init(page: page, kind: .solid, start: a, end: b, width: width, ink: ink)
        self.solid = solid
        fitSolid(to: b, from: a)
    }

    /// Cadre au millimètre près ; carré pour un cube ou une boule.
    mutating func fitSolid(to p: CGPoint, from o: CGPoint) {
        let mm = Self.millimeter
        var w = abs(p.x - o.x), h = abs(p.y - o.y)
        if solid?.isSquare == true { w = max(w, h); h = w }
        if solid == .cube {
            let k = 1 - Solid.depth
            w = max(5, (w * k / mm).rounded()) * mm / k // l'arête tombe juste
            h = w
        } else {
            w = max(5, (w / mm).rounded()) * mm
            h = max(5, (h / mm).rounded()) * mm
        }
        let q = CGPoint(x: p.x < o.x ? o.x - w : o.x + w, y: p.y < o.y ? o.y - h : o.y + h)
        start = CGPoint(x: min(o.x, q.x), y: min(o.y, q.y))
        end = CGPoint(x: max(o.x, q.x), y: max(o.y, q.y))
    }

    /// Codage de côtés égaux : 1 à 3 petits traits au milieu.
    public init(page: Int, ticksOn edge: Side, width: CGFloat, ink: Ink) {
        let m = edge.middle
        self.init(page: page, kind: .ticks, start: m, end: CGPoint(x: m.x + edge.unit.dx * 5, y: m.y + edge.unit.dy * 5), width: width, ink: ink)
        count = 1
    }

    /// Petit carré d'un angle droit.
    public init(page: Int, rightAngleAt p: CGPoint, _ u: CGVector, _ v: CGVector, width: CGFloat, ink: Ink) {
        let s: CGFloat = 9
        self.init(page: page, kind: .rightAngle, start: p, end: CGPoint(x: p.x + u.dx * s, y: p.y + u.dy * s), width: width, ink: ink)
        third = CGPoint(x: p.x + v.dx * s, y: p.y + v.dy * s)
    }

    /// Ajoute un point. Une courbe se lit de gauche à droite : l'ordre des clics ne compte pas.
    public mutating func append(_ p: CGPoint) {
        var list = points ?? []
        if kind == .curve {
            list.removeAll { abs($0.x - p.x) < 1.5 } // un seul point par abscisse
            list.insert(p, at: list.firstIndex { $0.x > p.x } ?? list.count)
        } else {
            list.append(p)
        }
        points = list
        syncEnds()
    }

    mutating func syncEnds() {
        if let first = points?.first, let last = points?.last { (start, end) = (first, last) }
    }

    /// Point suivant d'un polygone : trait redressé, longueur au millimètre.
    public func nextCorner(_ p: CGPoint) -> CGPoint { Self.rounded(Self.straightened(p, from: end), from: end) }

    /// Extrémités dessinées : une droite dépasse ses deux points, une demi-droite un seul.
    var drawnEnds: Side {
        let e = Side(start, end), k: CGFloat = 34
        guard e.length > 0.5, kind == .line || kind == .ray else { return e }
        return Side(kind == .line ? CGPoint(x: start.x - e.unit.dx * k, y: start.y - e.unit.dy * k) : start,
                    CGPoint(x: end.x + e.unit.dx * k, y: end.y + e.unit.dy * k))
    }

    /// Côtés droits sur lesquels on peut s'appuyer.
    public var edges: [Side] {
        switch kind {
        case .segment: return [Side(start, end)]
        case .line, .ray: return [drawnEnds]
        case .angle: return [Side(start, end), Side(start, third ?? end)]
        case .rectangle:
            let r = box
            let c = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            return (0..<4).map { Side(c[$0], c[($0 + 1) % 4]) }
        case .polygon:
            guard let points, points.count > 1 else { return [] }
            return zip(points, points.dropFirst()).map { Side($0, $1) } + (isClosed == true ? [Side(points.last!, points[0])] : [])
        default: return []
        }
    }

    /// Points remarquables, qui attirent les nouveaux tracés.
    public var anchors: [CGPoint] {
        switch kind {
        case .point, .circle: [start]
        case .segment, .angle, .line, .ray: handles
        case .polygon, .curve: points ?? []
        case .rectangle: edges.map(\.a)
        default: []
        }
    }

    /// Courbe lisse passant par tous les points : exacte pour une droite et pour une parabole régulièrement échantillonnée.
    func curvePoints(step: CGFloat = 1.5) -> [CGPoint] {
        guard let p = points, p.count > 2 else { return points ?? [] }
        let n = p.count
        let slopes = zip(p, p.dropFirst()).map { ($1.y - $0.y) / max($1.x - $0.x, 0.01) }
        var tangents = [CGFloat](repeating: 0, count: n)
        for i in 1..<(n - 1) {
            let h0 = p[i].x - p[i - 1].x, h1 = p[i + 1].x - p[i].x
            tangents[i] = (slopes[i - 1] * h1 + slopes[i] * h0) / max(h0 + h1, 0.01)
        }
        tangents[0] = 2 * slopes[0] - tangents[1]
        tangents[n - 1] = 2 * slopes[n - 2] - tangents[n - 2]
        var result = [p[0]]
        for i in 0..<(n - 1) {
            let h = p[i + 1].x - p[i].x, count = max(2, Int(h / step))
            for k in 1...count {
                let t = CGFloat(k) / CGFloat(count), t2 = t * t, t3 = t2 * t
                let y0 = (2 * t3 - 3 * t2 + 1) * p[i].y + (t3 - 2 * t2 + t) * h * tangents[i]
                let y1 = (3 * t2 - 2 * t3) * p[i + 1].y + (t3 - t2) * h * tangents[i + 1]
                result.append(CGPoint(x: p[i].x + h * t, y: y0 + y1))
            }
        }
        return result
    }

    /// Trait des tracés géométriques, et sa partie en pointillés.
    var outline: (visible: CGPath, hidden: CGPath?)? {
        let path = CGMutablePath()
        switch kind {
        case .line, .ray: path.addLines(between: [drawnEnds.a, drawnEnds.b])
        case .polygon:
            guard let points, points.count > 1 else { return nil }
            path.addLines(between: points)
            if isClosed == true { path.closeSubpath() }
        case .curve:
            guard let points, points.count > 1 else { return nil }
            path.addLines(between: curvePoints())
        case .solid:
            guard let solid else { return nil }
            let paths = solid.paths(in: box)
            return (paths.visible, paths.hidden)
        case .ticks:
            let u = Side(start, end).unit, n = CGVector(dx: -u.dy, dy: u.dx), total = count ?? 1
            for i in 0..<total {
                let o = (CGFloat(i) - CGFloat(total - 1) / 2) * 3.5
                let c = CGPoint(x: start.x + u.dx * o, y: start.y + u.dy * o)
                // Légèrement penchés, comme à la main.
                path.addLines(between: [CGPoint(x: c.x - n.dx * 5 - u.dx * 1.5, y: c.y - n.dy * 5 - u.dy * 1.5),
                                        CGPoint(x: c.x + n.dx * 5 + u.dx * 1.5, y: c.y + n.dy * 5 + u.dy * 1.5)])
            }
        case .rightAngle:
            guard let third else { return nil }
            path.addLines(between: [end, CGPoint(x: end.x + third.x - start.x, y: end.y + third.y - start.y), third])
        default: return nil
        }
        return (path, nil)
    }
}
