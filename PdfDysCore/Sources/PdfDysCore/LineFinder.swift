import CoreGraphics
import PDFKit

/// Trouve la ligne sur laquelle poser le texte, en regardant uniquement autour d'un point.
///
/// Même méthode pour un PDF, un scan ou une photo : on lit les pixels de la page.
/// Rien n'est cherché avant que l'élève ne clique.
public final class LineFinder: @unchecked Sendable {
    private static let scale: CGFloat = 3 // pixels par point

    private let width: Int
    private let height: Int
    private let pixels: [UInt8]

    public init?(page: PDFPage) {
        let size = page.displaySize
        width = Int(size.width * Self.scale)
        height = Int(size.height * Self.scale)
        guard width > 0, height > 0 else { return nil }
        var buffer = [UInt8](repeating: 255, count: width * height)
        let (w, h) = (width, height)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.scaleBy(x: Self.scale, y: Self.scale)
            page.draw(with: .cropBox, to: context)
            return true
        }
        guard ok else { return nil }
        pixels = buffer
    }

    /// Cale un geste sur le trait imprimé qu'il suit, même en pointillés. Sans trait proche, le geste reste tel quel.
    public func printedLine(along edge: Side, reach: CGFloat = 5) -> Side {
        guard edge.length > 15 else { return edge }
        func brightness(_ p: CGPoint) -> Int {
            let x = Int(p.x * Self.scale), y = Int(p.y * Self.scale)
            return x >= 0 && y >= 0 && x < width && y < height ? Int(pixels[y * width + x]) : 255
        }
        let n = edge.normal, count = min(120, Int(edge.length))
        func darkness(_ da: CGFloat, _ db: CGFloat) -> CGFloat {
            var dark = 0
            for i in 0...count {
                let t = CGFloat(i) / CGFloat(count), o = da + (db - da) * t
                let p = CGPoint(x: edge.a.x + (edge.b.x - edge.a.x) * t + n.dx * o, y: edge.a.y + (edge.b.y - edge.a.y) * t + n.dy * o)
                if brightness(p) < 165 { dark += 1 }
            }
            return CGFloat(dark) / CGFloat(count + 1)
        }
        var best: (a: CGFloat, b: CGFloat, score: CGFloat) = (0, 0, 0)
        for da in stride(from: -reach, through: reach, by: 0.5) {
            for db in stride(from: -reach, through: reach, by: 0.5) {
                let score = darkness(da, db)
                if score > best.score + 0.001 || (abs(score - best.score) <= 0.001 && abs(da) + abs(db) < abs(best.a) + abs(best.b)) { best = (da, db, score) }
            }
        }
        guard best.score > 0.4 else { return edge }
        // Milieu de l'épaisseur du trait.
        var low: CGFloat = 0, high: CGFloat = 0
        while low > -3, darkness(best.a + low - 0.25, best.b + low - 0.25) > best.score * 0.8 { low -= 0.25 }
        while high < 3, darkness(best.a + high + 0.25, best.b + high + 0.25) > best.score * 0.8 { high += 0.25 }
        let a = best.a + (low + high) / 2, b = best.b + (low + high) / 2
        return Side(CGPoint(x: edge.a.x + n.dx * a, y: edge.a.y + n.dy * a), CGPoint(x: edge.b.x + n.dx * b, y: edge.b.y + n.dy * b))
    }

    /// - Parameters:
    ///   - point: position souhaitée du début de la ligne de base (origine en haut à gauche).
    ///   - maxDistance: au-delà, on laisse le texte où il est.
    /// - Returns: la hauteur de la ligne de base, ou `nil` s'il n'y a rien de proche.
    public func baseline(near point: CGPoint, maxDistance: CGFloat) -> CGFloat? {
        let s = Self.scale
        let cx = Int(point.x * s), cy = Int(point.y * s)
        guard cx >= 0, cx < width, cy >= 0, cy < height else { return nil }

        let halfW = Int(150 * s), halfH = Int((maxDistance + 14) * s)
        let x0 = max(0, cx - halfW), x1 = min(width - 1, cx + halfW)
        let rows = halfH * 2 + 1

        // Seuil relatif au fond local : fonctionne aussi sur un papier gris ou une case colorée.
        var histogram = [Int](repeating: 0, count: 256)
        var total = 0
        for y in max(0, cy - halfH)...min(height - 1, cy + halfH) {
            for x in x0...x1 { histogram[Int(pixels[y * width + x])] += 1 }
            total += x1 - x0 + 1
        }
        var background = 255, seen = 0
        while background > 0 {
            seen += histogram[background]
            if seen * 100 >= total * 15 { break }
            background -= 1
        }
        guard background > 70 else { return nil }
        let threshold = UInt8(Double(background) * 0.78)

        // Marge verticale supplémentaire pour suivre une page penchée.
        let slack = Int(150 * s * 0.036) + 1
        var ink: [(x: Int, y: Int)] = []
        for y in max(0, cy - halfH - slack)...min(height - 1, cy + halfH + slack) {
            for x in x0...x1 where pixels[y * width + x] < threshold { ink.append((x, y)) }
        }
        guard !ink.isEmpty else { return nil }

        func row(_ p: (x: Int, y: Int), _ slope: Double) -> Int {
            Int((Double(p.y - cy) - slope * Double(p.x - cx)).rounded()) + halfH
        }
        func profile(_ slope: Double, _ points: [(x: Int, y: Int)]) -> [Double] {
            var result = [Double](repeating: 0, count: rows)
            for p in points {
                let r = row(p, slope)
                if r >= 0, r < rows { result[r] += 1 }
            }
            return result
        }
        func sharpness(_ p: [Double]) -> Double {
            zip(p.dropFirst(), p).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
        }

        // Inclinaison locale : celle qui rend les lignes les plus nettes.
        var slope = 0.0
        let sparse = ink.filter { $0.x % 3 == 0 } // suffisant pour estimer l'angle
        var bestScore = sharpness(profile(0, sparse)) * 1.08
        for step in -5...5 where step != 0 {
            let candidate = Double(step) * 0.007
            let score = sharpness(profile(candidate, sparse))
            if score > bestScore { (slope, bestScore) = (candidate, score) }
        }

        var candidates: [(row: Double, weight: Double)] = []
        for side in [0, 1] {
            let from = side == 0 ? cx - Int(4 * s) : cx - Int(28 * s)
            let range = max(0, from)...min(width - 1, max(0, from) + Int(32 * s))
            for y in rules(in: range, ink: ink, rows: rows, row: { row($0, slope) }) {
                candidates.append((y, 0.8))
            }
        }
        // Les bordures verticales d'un tableau masqueraient la fin des lettres.
        var columnInk = [Int](repeating: 0, count: x1 - x0 + 1)
        for p in ink { columnInk[p.x - x0] += 1 }
        let letters = ink.filter { columnInk[$0.x - x0] < rows * 6 / 10 }
        // Sous un trait, l'encre chute aussi : ce n'est pas une ligne de texte.
        let ruleRows = candidates.map(\.row)
        candidates += textBaselines(profile(slope, letters))
            .filter { r in !ruleRows.contains { r > $0 + 1 && r < $0 + 6 * Double(s) } }
            .map { ($0, 1) }

        let limit = Double(maxDistance * s)
        let choice = candidates
            .map { (row: $0.row, distance: abs($0.row - Double(halfH)), weight: $0.weight) }
            .filter { $0.distance <= limit }
            .min { $0.distance * $0.weight < $1.distance * $1.weight }
        guard let choice else { return nil }
        return (CGFloat(cy) + CGFloat(choice.row) - CGFloat(halfH)) / s
    }

    /// Vrai s'il y a un trait ou des pointillés à écrire à droite de ce point, et non du texte.
    public func hasBlankLine(x: CGFloat, baseline: CGFloat) -> Bool {
        let s = Self.scale
        let x0 = max(0, Int(x * s)), x1 = min(width - 1, x0 + Int(24 * s))
        let y0 = max(0, Int((baseline - 1.8) * s)), y1 = min(height - 1, Int((baseline + 2.8) * s))
        guard x1 > x0, y1 > y0, textHeight(baseline: baseline - 1.5, from: x, to: x + 24) == nil else { return false }
        let inked = (x0...x1).filter { c in (y0...y1).contains { pixels[$0 * width + c] < 150 } }.count
        return inked * 5 > (x1 - x0)
    }

    /// Hauteur des lettres posées sur une ligne, entre deux abscisses. `nil` s'il n'y a pas de texte.
    public func textHeight(baseline: CGFloat, from left: CGFloat, to right: CGFloat) -> CGFloat? {
        let s = Self.scale
        let x0 = max(0, Int(left * s)), x1 = min(width - 1, Int(right * s)), bottom = Int(baseline * s) - Int(s)
        guard x1 > x0, bottom > 0, bottom < height else { return nil }
        var y = bottom, top = bottom, gap = 0
        while y >= max(0, bottom - Int(45 * s)), gap < Int(1.3 * s) {
            let row = pixels[(y * width + x0)...(y * width + x1)]
            if row.contains(where: { $0 < 140 }) { top = y; gap = 0 } else { gap += 1 }
            y -= 1
        }
        let result = baseline - CGFloat(top) / s
        return result > 4 && result < 42 ? result : nil
    }

    /// Traits et pointillés : une bande fine, continue et isolée sous le point cliqué.
    private func rules(in range: ClosedRange<Int>, ink: [(x: Int, y: Int)], rows: Int,
                       row: ((x: Int, y: Int)) -> Int) -> [Double] {
        let s = Self.scale
        let columns = range.count
        var grid = [Bool](repeating: false, count: rows * columns)
        var counts = [Double](repeating: 0, count: rows)
        for p in ink where range.contains(p.x) {
            let r = row(p)
            guard r >= 0, r < rows else { continue }
            grid[r * columns + p.x - range.lowerBound] = true
            counts[r] += 1
        }
        // Une rangée est « continue » si aucun vide ne dépasse 6 points.
        let maxGap = Int(6 * s)
        let continuous = (0..<rows).map { r -> Bool in
            guard counts[r] > 0 else { return false }
            var gap = 0
            for c in 0..<columns {
                gap = grid[r * columns + c] ? 0 : gap + 1
                if gap > maxGap { return false }
            }
            return true
        }

        var result: [Double] = []
        var r = 0
        while r < rows {
            guard continuous[r] else { r += 1; continue }
            var end = r
            while end + 1 < rows, continuous[end + 1] { end += 1 }
            defer { r = end + 1 }
            guard Double(end - r + 1) <= 3.2 * Double(s) else { continue }

            let band = counts[r...end].max() ?? 0
            let near = Int(1 * s), far = Int(3.5 * s)
            let above = counts[max(0, r - far)..<max(0, r - near)]
            let below = counts[min(rows, end + 1 + near)..<min(rows, end + 1 + far)]
            let around = (above.reduce(0, +) + below.reduce(0, +)) / Double(max(1, above.count + below.count))
            guard around <= band * 0.2 else { continue }

            let filled = (0..<columns).filter { c in (r...end).contains { grid[$0 * columns + c] } }.count
            let isSolid = Double(filled) > Double(columns) * 0.85
            // Sur un trait, on écrit juste au-dessus ; des pointillés sont déjà sur la ligne de base.
            result.append(isSolid ? Double(r) - 1.2 * Double(s) : Double(end + 1))
        }
        return result
    }

    /// Lignes de texte imprimé : l'encre chute brusquement sous la ligne de base.
    private func textBaselines(_ profile: [Double]) -> [Double] {
        let s = Int(Self.scale)
        func mean(_ from: Int, _ to: Int) -> Double {
            let a = max(0, from), b = min(profile.count, to)
            return a < b ? profile[a..<b].reduce(0, +) / Double(b - a) : 0
        }
        var drops = [Double](repeating: 0, count: profile.count)
        for r in profile.indices {
            let above = mean(r - 2 * s, r), below = mean(r + 1, r + 2 * s)
            guard above >= 2.2 * Double(s), below <= above * 0.45 else { continue }
            // Des lettres ont de la hauteur ; un trait ou des pointillés, non.
            let body = profile[max(0, r - 5 * s)..<r].filter { $0 >= above * 0.25 }.count
            guard body >= Int(3.6 * Double(s)) else { continue }
            drops[r] = above - below
        }
        return drops.indices.filter { r in
            drops[r] > 0 && (max(0, r - 4 * s)...min(drops.count - 1, r + 4 * s)).allSatisfy {
                drops[$0] < drops[r] || $0 >= r && drops[$0] <= drops[r]
            }
        }.map(Double.init)
    }
}
