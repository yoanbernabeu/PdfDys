import AppKit

/// Position de chaque case et de chaque trait. Partagée par l'écran, l'export et l'impression.
public struct MathLayout {
    public struct Run { var text: String, x: CGFloat, baseline: CGFloat, size: CGFloat }

    public struct Cell {
        public let id: MathCellID
        public internal(set) var rect: CGRect
        /// Abscisses du curseur, avant chaque caractère puis à la fin.
        public internal(set) var carets: [CGFloat]
        var isEmpty: Bool
        var isDiscreet: Bool // retenue ou case facultative
    }

    struct Line { var a: CGPoint, b: CGPoint, width: CGFloat, isGrid = false }

    /// Cases dans l'ordre de la touche Tab.
    public private(set) var cells: [Cell] = []
    private var runs: [Run] = []
    private var lines: [Line] = []
    private var bounds = CGRect.null
    /// Haut du cadre jusqu'à la première ligne de base.
    public private(set) var baseline: CGFloat = 0
    public var size: CGSize { bounds.size }
    /// Origine du repère, depuis le coin haut gauche du cadre.
    public private(set) var axesOrigin: CGPoint?
    public let unit: CGFloat

    /// 14 points de taille donnent une unité de 1 cm.
    static func unit(size: CGFloat) -> CGFloat { size / 14 * 72 / 2.54 }

    public init(_ item: MathItem) {
        unit = Self.unit(size: item.size)
        switch item.kind {
        case .expression: expression(item)
        case .addition, .subtraction, .multiplication: operation(item)
        case .division: division(item)
        case .table: table(item)
        case .axes: axes(item)
        case .numberLine: numberLine(item)
        }
        let shift = CGPoint(x: -bounds.minX, y: -bounds.minY)
        baseline = shift.y
        for i in cells.indices {
            cells[i].rect = cells[i].rect.offsetBy(dx: shift.x, dy: shift.y)
            cells[i].carets = cells[i].carets.map { $0 + shift.x }
        }
        for i in runs.indices { runs[i].x += shift.x; runs[i].baseline += shift.y }
        for i in lines.indices {
            lines[i].a.x += shift.x; lines[i].a.y += shift.y
            lines[i].b.x += shift.x; lines[i].b.y += shift.y
        }
        if item.kind == .axes { axesOrigin = shift }
        bounds.origin = .zero
    }

    // MARK: Briques

    private static func line(_ text: String, _ size: CGFloat, _ color: CGColor? = nil) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [.font: TextLayout.font(size: size)]
        if let color { attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = color }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static func width(_ text: String, _ size: CGFloat) -> CGFloat {
        text.isEmpty ? 0 : CGFloat(CTLineGetTypographicBounds(line(text, size), nil, nil, nil))
    }

    private mutating func add(_ rect: CGRect) { bounds = bounds.union(rect) }

    private mutating func stroke(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ width: CGFloat, grid: Bool = false) {
        lines.append(Line(a: CGPoint(x: x1, y: y1), b: CGPoint(x: x2, y: y2), width: width, isGrid: grid))
        add(CGRect(x: min(x1, x2), y: min(y1, y2), width: abs(x2 - x1), height: abs(y2 - y1)).insetBy(dx: -width, dy: -width))
    }

    private mutating func label(_ text: String, centerX: CGFloat, baseline: CGFloat, size: CGFloat) {
        let w = Self.width(text, size)
        runs.append(Run(text: text, x: centerX - w / 2, baseline: baseline, size: size))
        add(CGRect(x: centerX - w / 2, y: baseline - size, width: w, height: size * 1.25))
    }

    /// Texte libre, centré dans `rect`.
    private mutating func textCell(_ id: MathCellID, _ text: String, in rect: CGRect, baseline: CGFloat, size: CGFloat,
                                   isDiscreet: Bool = false) {
        let w = Self.width(text, size), x = rect.midX - w / 2
        let line = Self.line(text, size)
        let count = text.count
        let carets = (0...count).map { k -> CGFloat in
            let utf16 = text.prefix(k).utf16.count
            return x + (text.isEmpty ? 0 : CTLineGetOffsetForStringIndex(line, utf16, nil))
        }
        if !text.isEmpty { runs.append(Run(text: text, x: x, baseline: baseline, size: size)) }
        cells.append(Cell(id: id, rect: rect, carets: carets, isEmpty: text.isEmpty, isDiscreet: isDiscreet))
        add(rect)
    }

    private func box(_ x: CGFloat, _ width: CGFloat, _ baseline: CGFloat, _ size: CGFloat) -> CGRect {
        CGRect(x: x, y: baseline - size * 0.95, width: width, height: size * 1.22)
    }

    // MARK: Fractions, puissances, racines

    private mutating func expression(_ item: MathItem) {
        let s = item.size
        var x: CGFloat = 0
        add(box(0, 1, 0, s))
        for (i, part) in item.parts.enumerated() {
            switch part.kind {
            case .text:
                let w = Self.width(part.values[0], s)
                textCell(.part(i, 0), part.values[0], in: box(x, max(w, 3), 0, s), baseline: 0, size: s, isDiscreet: true)
                x += max(w, 3)
            case .fraction:
                let f = s * 0.88, bar = -s * 0.36
                let w = max(Self.width(part.values[0], f), Self.width(part.values[1], f), f * 0.85) + s * 0.3
                x += s * 0.12
                textCell(.part(i, 0), part.values[0], in: box(x, w, bar - f * 0.42, f), baseline: bar - f * 0.42, size: f)
                textCell(.part(i, 1), part.values[1], in: box(x, w, bar + f * 1.08, f), baseline: bar + f * 1.08, size: f)
                stroke(x, bar, x + w, bar, max(0.8, s / 14))
                x += w + s * 0.12
            case .power:
                let f = s * 0.66, w = max(Self.width(part.values[0], f), f * 0.7)
                textCell(.part(i, 0), part.values[0], in: box(x, w, -s * 0.48, f), baseline: -s * 0.48, size: f)
                x += w + s * 0.06
            case .root:
                let w = max(Self.width(part.values[0], s), s * 0.7), top = -s * 1.02, pen = max(0.8, s / 14)
                stroke(x, -s * 0.38, x + s * 0.14, -s * 0.46, pen)
                stroke(x + s * 0.14, -s * 0.46, x + s * 0.34, s * 0.1, pen)
                stroke(x + s * 0.34, s * 0.1, x + s * 0.56, top, pen)
                stroke(x + s * 0.56, top, x + s * 0.68 + w, top, pen)
                textCell(.part(i, 0), part.values[0], in: box(x + s * 0.62, w, 0, s), baseline: 0, size: s)
                x += s * 0.78 + w
            }
        }
    }

    // MARK: Opérations posées

    /// Chiffres d'un nombre avec leur rang, et virgule éventuelle juste après.
    static func digits(_ text: String, alignedOnComma: Bool) -> [(character: String, rank: Int, hasComma: Bool)] {
        let sides = text.split(separator: ",", omittingEmptySubsequences: false)
        let whole = sides.first.map(String.init) ?? "", decimals = sides.count > 1 ? String(sides[1]) : ""
        let shift = alignedOnComma ? 0 : decimals.count
        let all = Array(whole + decimals)
        return all.enumerated().map { i, c in
            (String(c), whole.count - 1 - i + shift, sides.count > 1 && i == whole.count - 1)
        }
    }

    private mutating func digitCell(_ id: MathCellID, _ value: String, x: CGFloat, baseline: CGFloat, width: CGFloat,
                                    height: CGFloat, size: CGFloat, isDiscreet: Bool = false) {
        let digit = value.replacingOccurrences(of: ",", with: "")
        let rect = CGRect(x: x, y: baseline - height * 0.74, width: width, height: height)
        textCell(id, digit, in: rect, baseline: baseline, size: size, isDiscreet: isDiscreet)
        if value.contains(",") { comma(x: x + width, baseline: baseline, size: size) }
        cells[cells.count - 1].isEmpty = value.isEmpty
    }

    private mutating func comma(x: CGFloat, baseline: CGFloat, size: CGFloat) {
        runs.append(Run(text: ",", x: x - size * 0.18, baseline: baseline, size: size))
    }

    /// Un nombre entier dans une rangée : chaque chiffre tombe dans sa colonne.
    private mutating func numberCell(_ index: Int, _ text: String, row: CGRect, baseline: CGFloat, size: CGFloat, cell w: CGFloat,
                                     alignedOnComma: Bool, x xOf: (Int) -> CGFloat) {
        let digits = Self.digits(text, alignedOnComma: alignedOnComma)
        var carets: [CGFloat] = [], next = 0
        for character in text {
            if character == "," {
                carets.append(next > 0 ? xOf(digits[next - 1].rank) + w - 1 : xOf(0))
            } else {
                carets.append(xOf(digits[next].rank) + w * 0.12)
                next += 1
            }
        }
        carets.append(digits.last.map { xOf($0.rank) + w } ?? xOf(0) + w * 0.5)
        for d in digits {
            label(d.character, centerX: xOf(d.rank) + w / 2, baseline: baseline, size: size)
            if d.hasComma { comma(x: xOf(d.rank) + w, baseline: baseline, size: size) }
        }
        cells.append(Cell(id: .number(index), rect: row, carets: carets, isEmpty: text.isEmpty, isDiscreet: false))
        add(row)
    }

    private mutating func operation(_ item: MathItem) {
        let s = item.size, w = s * 1.05, h = s * 1.5
        let isMultiplication = item.kind == .multiplication
        let numbers = item.numbers.map { Self.digits($0, alignedOnComma: !isMultiplication) }
        let used = item.usedCells()
        let ranks = numbers.flatMap { $0.map(\.rank) }
        let natural = isMultiplication ? numbers.reduce(0) { $0 + $1.count } - 1 : (ranks.max() ?? 0) + 1
        let high = max(natural, 2, used.map(\.column).max() ?? 0)
        let low = min(ranks.min() ?? 0, 0)
        let xOf = { (rank: Int) in CGFloat(high - rank + 1) * w }
        let right = xOf(low) + w

        var y: CGFloat = 0
        for (i, text) in item.numbers.enumerated() {
            numberCell(i, text, row: CGRect(x: w, y: y - h * 0.74, width: right - w, height: h), baseline: y, size: s, cell: w,
                       alignedOnComma: !isMultiplication, x: xOf)
            if i > 0 {
                let sign = item.kind == .addition ? "+" : item.kind == .subtraction ? "−" : "×"
                label(sign, centerX: w / 2, baseline: y, size: s)
            }
            y += h
        }
        let pen = max(0.8, s / 14)
        func grid(_ row: Int, _ layout: inout MathLayout) {
            for rank in low...high {
                layout.digitCell(.cell(row, rank), item[.cell(row, rank)], x: xOf(rank), baseline: y, width: w, height: h, size: s)
            }
        }
        // Multiplication à plusieurs chiffres : une ligne par produit partiel.
        let partials = isMultiplication && numbers[1].count > 1 ? numbers[1].count : 0
        if partials > 0 {
            stroke(0, y - h * 0.78, right, y - h * 0.78, pen)
            y += h * 0.12
            for row in 1...partials {
                grid(row, &self)
                if row == partials { label("+", centerX: w / 2, baseline: y, size: s) }
                y += h
            }
        }
        stroke(0, y - h * 0.78, right, y - h * 0.78, pen)
        y += h * 0.12
        grid(MathItem.resultRow, &self)
        if !isMultiplication, item.numbers.contains(where: { $0.contains(",") }) { comma(x: xOf(0) + w, baseline: y, size: s) }
        for rank in low...high where rank > low {
            digitCell(.cell(MathItem.carryRow, rank), item[.cell(MathItem.carryRow, rank)], x: xOf(rank), baseline: -h * 0.86,
                      width: w, height: s * 0.95, size: s * 0.62, isDiscreet: true)
        }
    }

    private mutating func division(_ item: MathItem) {
        let s = item.size, w = s * 1.05, h = s * 1.5, pen = max(0.8, s / 14)
        let used = item.usedCells()
        let dividend = Self.digits(item.numbers[0], alignedOnComma: false)
        let columns = max(dividend.count + 1, 4, (used.map(\.column).max() ?? -1) + 2)
        let rows = max(4, (used.map(\.row).max() ?? 0) + 1)
        let left = CGFloat(columns) * w
        numberCell(0, item.numbers[0], row: CGRect(x: 0, y: -h * 0.74, width: left, height: h), baseline: 0, size: s, cell: w,
                   alignedOnComma: false) { CGFloat(dividend.count - 1 - $0) * w }
        let bar = left + w * 0.3, start = bar + w * 0.3
        let side = max(Self.width(item.numbers[1], s), Self.width(item.numbers[2], s), w * 2.6) + w * 0.4
        textCell(.number(1), item.numbers[1], in: CGRect(x: start, y: -h * 0.74, width: side, height: h), baseline: 0, size: s)
        textCell(.number(2), item.numbers[2], in: CGRect(x: start, y: h * 0.4, width: side, height: h), baseline: h * 1.14, size: s)
        stroke(bar, -h * 0.8, bar, CGFloat(rows) * h + h * 0.3, pen)
        stroke(bar, h * 0.33, start + side, h * 0.33, pen)
        for row in 1...rows {
            for column in 0..<columns {
                digitCell(.cell(row, column), item[.cell(row, column)], x: CGFloat(column) * w, baseline: CGFloat(row) * h,
                          width: w, height: h, size: s, isDiscreet: true)
            }
        }
    }

    // MARK: Tableau, repère, droite graduée

    private mutating func table(_ item: MathItem) {
        let s = item.size, h = s * 2, pen = max(0.7, s / 16)
        let widths = (0..<item.columns).map { c in
            max(s * 3.4, ((0..<item.rows).map { Self.width(item[.cell($0, c)], s) }.max() ?? 0) + s)
        }
        let total = widths.reduce(0, +), top = -s * 1.36
        for r in 0..<item.rows {
            var x: CGFloat = 0
            for c in 0..<item.columns {
                textCell(.cell(r, c), item[.cell(r, c)], in: CGRect(x: x, y: top + CGFloat(r) * h, width: widths[c], height: h),
                         baseline: CGFloat(r) * h, size: s, isDiscreet: true)
                x += widths[c]
            }
        }
        for r in 0...item.rows { stroke(0, top + CGFloat(r) * h, total, top + CGFloat(r) * h, pen) }
        var x: CGFloat = 0
        for c in 0...item.columns {
            stroke(x, top, x, top + CGFloat(item.rows) * h, pen)
            if c < item.columns { x += widths[c] }
        }
    }

    private mutating func axes(_ item: MathItem) {
        let n = item.columns, u = unit, f = item.size * 0.62, end = CGFloat(n) * u + u * 0.5, a = u * 0.16
        let isPositive = item.rows == 1, low = isPositive ? 0 : -n, back = isPositive ? 0 : -end
        let edge = CGFloat(n) * u, lowEdge = CGFloat(low) * u
        for i in low...n where i != 0 {
            let p = CGFloat(i) * u
            stroke(p, -edge, p, -lowEdge, 0.5, grid: true)
            stroke(lowEdge, -p, edge, -p, 0.5, grid: true)
        }
        stroke(back, 0, end, 0, 1)
        stroke(0, -back, 0, -end, 1)
        stroke(end - a, -a * 0.7, end, 0, 1); stroke(end - a, a * 0.7, end, 0, 1)
        stroke(-a * 0.7, -end + a, 0, -end, 1); stroke(a * 0.7, -end + a, 0, -end, 1)
        for i in low...n where i != 0 {
            let p = CGFloat(i) * u, text = "\(i)".replacingOccurrences(of: "-", with: "−")
            stroke(p, -2, p, 2, 1); stroke(-2, -p, 2, -p, 1)
            label(text, centerX: p, baseline: f * 1.35, size: f)
            label(text, centerX: -f * 0.95, baseline: -p + f * 0.35, size: f)
        }
        label("0", centerX: -f * 0.7, baseline: f * 1.35, size: f)
    }

    private mutating func numberLine(_ item: MathItem) {
        let u = unit, f = item.size * 0.72, end = CGFloat(item.columns) * u + u * 0.5, a = u * 0.16
        stroke(-u * 0.3, 0, end, 0, 1)
        stroke(end - a, -a * 0.7, end, 0, 1); stroke(end - a, a * 0.7, end, 0, 1)
        for i in 0...item.columns {
            let p = CGFloat(i) * u
            stroke(p, -5, p, 5, 1)
            label("\((item.origin + i) * (item.step ?? 1))".replacingOccurrences(of: "-", with: "−"), centerX: p, baseline: 7 + f, size: f)
            if i < item.columns, item.rows > 1 {
                for k in 1..<item.rows { let q = p + u * CGFloat(k) / CGFloat(item.rows); stroke(q, -3, q, 3, 0.7) }
            }
        }
    }

    // MARK: Dessin

    /// - Parameter showsCells: affiche les cases à remplir ; à l'écran seulement, jamais sur le rendu.
    public func draw(in context: CGContext, at origin: CGPoint, ink: Ink, showsCells: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        let color = ink.color.cgColor
        if showsCells {
            for cell in cells where cell.isEmpty {
                context.setStrokeColor(color.copy(alpha: cell.isDiscreet ? 0.14 : 0.4)!)
                context.setLineWidth(0.6)
                context.addPath(CGPath(roundedRect: cell.rect.insetBy(dx: 0.8, dy: 0.8), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
                if cell.rect.width > 5 { context.strokePath() } else { context.beginPath() }
            }
        }
        context.setLineCap(.round)
        for line in lines {
            context.setStrokeColor(line.isGrid ? CGColor(gray: 0.72, alpha: 1) : color)
            context.setLineWidth(line.width)
            context.strokeLineSegments(between: [line.a, line.b])
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for run in runs {
            context.textPosition = CGPoint(x: run.x, y: run.baseline)
            CTLineDraw(Self.line(run.text, run.size, color), context)
        }
    }
}

extension MathItem {
    public var frame: CGRect {
        let layout = MathLayout(self)
        return CGRect(origin: CGPoint(x: x, y: baseline - layout.baseline), size: layout.size)
    }

    /// Intersection de la grille la plus proche (demi-unités), pour placer un point sur un repère.
    public func gridPoint(near p: CGPoint, distance: CGFloat) -> CGPoint? {
        guard kind == .axes else { return nil }
        let layout = MathLayout(self)
        guard let origin = layout.axesOrigin, frame.contains(p) else { return nil }
        let o = CGPoint(x: x + origin.x, y: baseline - layout.baseline + origin.y), step = layout.unit / 2
        let q = CGPoint(x: o.x + ((p.x - o.x) / step).rounded() * step, y: o.y + ((p.y - o.y) / step).rounded() * step)
        return hypot(p.x - q.x, p.y - q.y) <= distance ? q : nil
    }
}
