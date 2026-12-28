import AppKit

/// Un tracé de l'élève : toujours droit et net, même si le geste tremble.
/// Coordonnées en points, origine en haut à gauche de la page affichée.
public struct MarkItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case highlight, ellipse, underline, arrow, link
        case segment, circle, angle, point
        case strike, rectangle, pen, image
        case line, ray, polygon, curve, solid, ticks, rightAngle

        /// Se trace d'un point à un autre : en glissant, ou en deux clics.
        public var joinsTwoPoints: Bool { [.arrow, .link, .segment, .circle, .angle, .line, .ray].contains(self) }
    }

    public var id: UUID
    public var page: Int
    public var kind: Kind
    /// Extrémités du trait, coins opposés d'une ellipse, centre et bord d'un cercle, sommet et côté d'un angle.
    public var start: CGPoint
    public var end: CGPoint
    /// Second côté d'un angle.
    public var third: CGPoint?
    /// Tracé à main levée, sommets d'un polygone ou points d'une courbe.
    public var points: [CGPoint]?
    /// Image collée, en JPEG ou PNG.
    public var image: Data?
    public var solid: Solid?
    public var isClosed: Bool?
    /// Nombre de traits d'un codage.
    public var count: Int?
    /// Épaisseur du trait, ou hauteur de la bande pour le surligneur.
    public var width: CGFloat
    public var ink: Ink

    public init(id: UUID = UUID(), page: Int, kind: Kind, start: CGPoint, end: CGPoint, width: CGFloat, ink: Ink) {
        (self.id, self.page, self.kind) = (id, page, kind)
        (self.start, self.end, self.width, self.ink) = (start, end, width, ink)
    }

    /// Régularise un geste.
    /// - Parameter baseline: ligne de texte proche du départ, s'il y en a une.
    public init(page: Int, kind: Kind, from a: CGPoint, to b: CGPoint, baseline: CGFloat?, width: CGFloat, ink: Ink) {
        var start = a, end = b
        let left = min(a.x, b.x), right = max(a.x, b.x)
        switch kind {
        case .highlight, .underline, .strike:
            let y = baseline.map { $0 + Self.offset(of: kind) } ?? a.y
            (start, end) = (CGPoint(x: left, y: y), CGPoint(x: right, y: y))
        case .ellipse:
            if abs(b.y - a.y) < 14 {
                // Glisser le long d'un mot suffit à l'entourer.
                let y = baseline.map { $0 - 4 } ?? (a.y + b.y) / 2
                (start, end) = (CGPoint(x: left - 7, y: y - 12), CGPoint(x: right + 7, y: y + 12))
            } else {
                (start, end) = (CGPoint(x: left, y: min(a.y, b.y)), CGPoint(x: right, y: max(a.y, b.y)))
            }
        case .arrow, .link, .line, .ray:
            end = Self.straightened(b, from: a)
        case .segment, .angle:
            end = Self.rounded(Self.straightened(b, from: a), from: a)
        case .circle:
            end = Self.rounded(b, from: a)
        case .point:
            end = a
        case .rectangle, .image:
            // Côtés au millimètre près.
            let w = max(1, ((right - left) / Self.millimeter).rounded()) * Self.millimeter
            let h = max(1, (abs(b.y - a.y) / Self.millimeter).rounded()) * Self.millimeter
            start = CGPoint(x: b.x < a.x ? a.x - w : a.x, y: b.y < a.y ? a.y - h : a.y)
            end = CGPoint(x: start.x + w, y: start.y + h)
        case .pen, .polygon, .curve, .solid, .ticks, .rightAngle:
            break
        }
        self.init(page: page, kind: kind, start: start, end: end, width: width, ink: ink)
        if kind == .angle { third = Self.rotated(end, around: start, by: -.pi / 4) }
    }

    /// Position de la bande ou du trait par rapport à la ligne de base du texte.
    public static func offset(of kind: Kind) -> CGFloat { kind == .underline ? 2.5 : -4 }

    public var isBand: Bool { kind == .highlight || kind == .underline || kind == .strike }

    /// Trait de crayon : le tremblement est lissé, le geste est respecté.
    public init(page: Int, pen raw: [CGPoint], width: CGFloat, ink: Ink) {
        var points: [CGPoint] = []
        for p in raw where points.last.map({ hypot($0.x - p.x, $0.y - p.y) > 1.2 }) ?? true { points.append(p) }
        for _ in 0..<2 where points.count > 4 {
            let copy = points
            for i in 1..<(points.count - 1) {
                points[i] = CGPoint(x: (copy[i - 1].x + 2 * copy[i].x + copy[i + 1].x) / 4,
                                    y: (copy[i - 1].y + 2 * copy[i].y + copy[i + 1].y) / 4)
            }
        }
        self.init(page: page, kind: .pen, start: points.first ?? .zero, end: points.last ?? .zero, width: width, ink: ink)
        self.points = points
    }

    public init(page: Int, image: Data, frame: CGRect) {
        self.init(page: page, kind: .image, start: frame.origin, end: CGPoint(x: frame.maxX, y: frame.maxY), width: 1, ink: .black)
        self.image = image
    }

    /// Presque horizontal ou vertical : on redresse.
    static func straightened(_ p: CGPoint, from o: CGPoint) -> CGPoint {
        let dx = abs(p.x - o.x), dy = abs(p.y - o.y), limit: CGFloat = 0.07 // environ 4°
        if dy < dx * limit { return CGPoint(x: p.x, y: o.y) }
        if dx < dy * limit { return CGPoint(x: o.x, y: p.y) }
        return p
    }

    static let millimeter: CGFloat = 72 / 25.4

    /// Longueur au millimètre près, pour pouvoir tracer exactement 5 cm.
    static func rounded(_ p: CGPoint, from o: CGPoint) -> CGPoint {
        let length = hypot(p.x - o.x, p.y - o.y)
        guard length > 0 else { return p }
        let k = max(1, (length / millimeter).rounded()) * millimeter / length
        return CGPoint(x: o.x + (p.x - o.x) * k, y: o.y + (p.y - o.y) * k)
    }

    private static func rotated(_ p: CGPoint, around o: CGPoint, by angle: CGFloat) -> CGPoint {
        let x = p.x - o.x, y = p.y - o.y
        return CGPoint(x: o.x + x * cos(angle) - y * sin(angle), y: o.y + x * sin(angle) + y * cos(angle))
    }

    /// Ouverture signée d'un angle, entre -180° et 180°.
    private var opening: CGFloat {
        guard let third else { return 0 }
        let a = atan2(third.y - start.y, third.x - start.x) - atan2(end.y - start.y, end.x - start.x)
        return atan2(sin(a), cos(a))
    }

    /// Ce qu'indiquerait la règle ou le rapporteur. Affiché pendant le tracé, jamais écrit sur la fiche.
    public var measure: String? {
        func cm(_ v: CGFloat) -> String {
            Double((v / Self.millimeter).rounded() / 10)
                .formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))
        }
        if kind == .solid, let solid {
            let side = box.width - min(box.width, box.height) * Solid.depth
            switch solid {
            case .cube: return "Arête : \(cm(side)) cm"
            case .cuboid: return "Face avant : \(cm(side)) cm sur \(cm(box.height - box.width + side)) cm"
            case .cylinder, .cone, .ball: return "Diamètre : \(cm(box.width)) cm"
            case .prism, .pyramid: return nil
            }
        }
        if kind == .polygon, isClosed != true, let points, points.count > 1 {
            return "\(cm(Side(points[points.count - 2], points[points.count - 1]).length)) cm"
        }
        if kind == .rectangle { return "\(cm(box.width)) cm sur \(cm(box.height)) cm" }
        let length = (hypot(end.x - start.x, end.y - start.y) / Self.millimeter).rounded() / 10
        let text = Double(length).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))
        return switch kind {
        case .segment: "\(text) cm"
        case .circle: "Rayon : \(text) cm"
        case .angle: "\(Int((abs(opening) * 180 / .pi).rounded()))°"
        default: nil
        }
    }

    /// Points que l'on peut reprendre.
    public var handles: [CGPoint] {
        switch kind {
        case .point, .pen, .ticks, .rightAngle: []
        case .polygon, .curve: points ?? []
        default: [start, end] + (third.map { [$0] } ?? [])
        }
    }

    public mutating func move(dx: CGFloat, dy: CGFloat) {
        start.x += dx; end.x += dx
        start.y += dy; end.y += dy
        third?.x += dx; third?.y += dy
        points = points?.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    /// Reprend une extrémité.
    public mutating func moveHandle(_ index: Int, to p: CGPoint) {
        switch (kind, index) {
        case (.point, _), (.pen, _), (.ticks, _), (.rightAngle, _): return
        case (.polygon, _):
            points?[index] = p
            syncEnds()
        case (.curve, _):
            guard let list = points, list.indices.contains(index) else { return }
            // Un point ne double pas ses voisins.
            let low = index > 0 ? list[index - 1].x + 2 : -.infinity, high = index < list.count - 1 ? list[index + 1].x - 2 : .infinity
            points?[index] = CGPoint(x: max(low, min(high, p.x)), y: p.y)
            syncEnds()
        case (.solid, _): fitSolid(to: p, from: index == 0 ? end : start)
        case (.image, _):
            // L'image garde ses proportions.
            let ratio = box.height / max(box.width, 1), fixed = index == 0 ? end : start
            let w = max(14, index == 0 ? fixed.x - p.x : p.x - fixed.x)
            let moved = CGPoint(x: fixed.x + (index == 0 ? -w : w), y: fixed.y + (index == 0 ? -w : w) * ratio)
            if index == 0 { start = moved } else { end = moved }
        case (.circle, 0), (.angle, 0): move(dx: p.x - start.x, dy: p.y - start.y)
        case (.circle, _), (.segment, 1): end = Self.rounded(kind == .circle ? p : Self.straightened(p, from: start), from: start)
        case (.segment, _): start = Self.rounded(Self.straightened(p, from: end), from: end)
        case (.angle, 1):
            let turn = opening
            end = Self.rounded(Self.straightened(p, from: start), from: start)
            third = Self.rotated(end, around: start, by: turn)
        case (.angle, _):
            // Degré par degré, comme au rapporteur.
            let a = atan2(p.y - start.y, p.x - start.x) - atan2(end.y - start.y, end.x - start.x)
            third = Self.rotated(end, around: start, by: (atan2(sin(a), cos(a)) * 180 / .pi).rounded() * .pi / 180)
        default: moveEnd(isStart: index == 0, to: p)
        }
    }

    private mutating func moveEnd(isStart: Bool, to p: CGPoint) {
        let fixed = isStart ? end : start
        let moved: CGPoint = switch kind {
        case .highlight, .underline, .strike: CGPoint(x: p.x, y: fixed.y)
        case .ellipse, .rectangle: p
        default: Self.straightened(p, from: fixed)
        }
        if isStart { start = moved } else { end = moved }
    }

    public var box: CGRect {
        if kind == .circle {
            let r = hypot(end.x - start.x, end.y - start.y)
            return CGRect(x: start.x - r, y: start.y - r, width: 2 * r, height: 2 * r)
        }
        if let points, let first = points.first {
            return points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        let box = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        return third.map { box.union(CGRect(origin: $0, size: .zero)) } ?? box
    }

    /// Zone réellement dessinée.
    public var frame: CGRect {
        if let outline {
            let bounds = outline.hidden.map { outline.visible.boundingBox.union($0.boundingBox) } ?? outline.visible.boundingBox
            return bounds.insetBy(dx: -width - 1, dy: -width - 1)
        }
        return switch kind {
        case .image: box
        case .highlight: box.insetBy(dx: 0, dy: -width / 2)
        case .underline, .strike, .rectangle, .pen, .ellipse, .segment, .circle, .angle,
             .line, .ray, .polygon, .curve, .solid, .ticks, .rightAngle: box.insetBy(dx: -width - 2, dy: -width - 2)
        case .point: box.insetBy(dx: -4 - 2 * width, dy: -4 - 2 * width)
        case .arrow, .link: box.insetBy(dx: -headSize - width, dy: -headSize - width)
        }
    }

    public func isHit(by p: CGPoint, tolerance: CGFloat) -> Bool {
        if let outline {
            let path = CGMutablePath()
            path.addPath(outline.visible)
            outline.hidden.map { path.addPath($0) }
            return path.copy(strokingWithWidth: 2 * tolerance + width, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(p)
        }
        switch kind {
        case .highlight:
            return frame.insetBy(dx: -2, dy: 0).contains(p)
        case .image:
            return box.contains(p)
        case .rectangle:
            return box.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !box.insetBy(dx: tolerance, dy: tolerance).contains(p)
        case .pen:
            return (points ?? []).contains { hypot($0.x - p.x, $0.y - p.y) <= tolerance + width / 2 + 1 }
        case .ellipse:
            let rx = max(box.width / 2, 1), ry = max(box.height / 2, 1)
            let r = hypot((p.x - box.midX) / rx, (p.y - box.midY) / ry)
            return abs(r - 1) * min(rx, ry) <= tolerance + width / 2
        case .circle:
            // Le trait, ou le centre.
            let d = hypot(p.x - start.x, p.y - start.y)
            return abs(d - box.width / 2) <= tolerance + width / 2 || d <= tolerance
        case .point:
            return hypot(p.x - start.x, p.y - start.y) <= tolerance + 3
        case .underline, .strike, .arrow, .link, .segment, .line, .ray, .polygon, .curve, .solid, .ticks, .rightAngle:
            return distance(from: p, to: end) <= tolerance + width / 2
        case .angle:
            return min(distance(from: p, to: end), distance(from: p, to: third ?? end)) <= tolerance + width / 2
        }
    }

    /// Distance au segment qui part de `start`.
    private func distance(from p: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = max(dx * dx + dy * dy, 0.001)
        let t = min(max(((p.x - start.x) * dx + (p.y - start.y) * dy) / length, 0), 1)
        return hypot(p.x - start.x - t * dx, p.y - start.y - t * dy)
    }

    private var headSize: CGFloat { 7 + 2.5 * width }

    private static let cache = NSCache<NSUUID, CGImage>()

    private static func decode(_ data: Data, id: UUID) -> CGImage? {
        if let image = cache.object(forKey: id as NSUUID) { return image }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache.setObject(image, forKey: id as NSUUID)
        return image
    }

    private func cross(at p: CGPoint, radius r: CGFloat, in context: CGContext) {
        context.strokeLineSegments(between: [
            CGPoint(x: p.x - r, y: p.y - r), CGPoint(x: p.x + r, y: p.y + r),
            CGPoint(x: p.x - r, y: p.y + r), CGPoint(x: p.x + r, y: p.y - r),
        ])
    }

    /// Contexte orienté vers le bas, comme la page.
    public func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let color = ink.color.cgColor
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if let outline {
            if kind == .ticks || kind == .rightAngle { context.setLineWidth(max(0.8, width * 0.6)) }
            context.addPath(outline.visible)
            context.strokePath()
            if let hidden = outline.hidden {
                context.setLineWidth(max(0.7, width * 0.6))
                context.setLineDash(phase: 0, lengths: [4, 3.5])
                context.addPath(hidden)
                context.strokePath()
            }
            return
        }
        switch kind {
        case .line, .ray, .polygon, .curve, .solid, .ticks, .rightAngle:
            // Premier point posé, en attendant le suivant.
            context.fillEllipse(in: CGRect(x: start.x - width, y: start.y - width, width: 2 * width, height: 2 * width))
        case .highlight:
            context.setBlendMode(.multiply) // le texte imprimé reste bien noir
            context.setFillColor(ink.highlightColor.cgColor)
            let radius = min(2, frame.width / 2)
            context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        case .ellipse:
            context.strokeEllipse(in: box)
        case .rectangle:
            context.stroke(box)
        case .image:
            guard let image = image.flatMap({ Self.decode($0, id: id) }) else { return }
            context.translateBy(x: box.minX, y: box.maxY)
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(origin: .zero, size: box.size))
        case .pen:
            guard let points, let first = points.first else { return }
            context.move(to: first)
            for (a, b) in zip(points.dropFirst(), points.dropFirst(2)) {
                context.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            context.addLine(to: points.last!)
            context.strokePath()
        case .underline, .strike, .segment:
            context.strokeLineSegments(between: [start, end])
        case .circle:
            context.strokeEllipse(in: box)
            context.setLineWidth(min(width, 1))
            cross(at: start, radius: 2.5, in: context)
        case .point:
            context.setLineWidth(min(width, 2) * 0.75)
            cross(at: start, radius: 3 + width / 2, in: context)
        case .angle:
            let third = third ?? end
            context.strokeLineSegments(between: [start, end, start, third])
            let radius = min(22, hypot(end.x - start.x, end.y - start.y) * 0.4)
            let from = atan2(end.y - start.y, end.x - start.x)
            context.setLineWidth(max(0.8, width * 0.6))
            context.addArc(center: start, radius: radius, startAngle: from, endAngle: from + opening, clockwise: opening < 0)
            context.strokePath()
        case .link:
            context.strokeLineSegments(between: [start, end])
            let r = 2 + width * 0.7
            for p in [start, end] { context.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        case .arrow:
            let angle = atan2(end.y - start.y, end.x - start.x)
            context.strokeLineSegments(between: [start, end])
            context.beginPath()
            context.move(to: CGPoint(x: end.x - headSize * cos(angle - 0.5), y: end.y - headSize * sin(angle - 0.5)))
            context.addLine(to: end)
            context.addLine(to: CGPoint(x: end.x - headSize * cos(angle + 0.5), y: end.y - headSize * sin(angle + 0.5)))
            context.strokePath()
        }
    }
}

extension Ink {
    /// Teintes du surligneur. Le noir n'aurait pas de sens : il devient jaune.
    public var highlightColor: NSColor {
        switch self {
        case .black: NSColor(srgbRed: 1.0, green: 0.92, blue: 0.30, alpha: 1)
        case .blue: NSColor(srgbRed: 0.62, green: 0.85, blue: 1.0, alpha: 1)
        case .red: NSColor(srgbRed: 1.0, green: 0.70, blue: 0.80, alpha: 1)
        case .green: NSColor(srgbRed: 0.68, green: 0.94, blue: 0.62, alpha: 1)
        }
    }

    public var highlightLabel: String {
        switch self {
        case .black: "Jaune"
        case .blue: "Bleu clair"
        case .red: "Rose"
        case .green: "Vert clair"
        }
    }
}
