import CoreGraphics
import Foundation

/// Saisie au clavier dans un objet de maths : curseur, passage d'une case à l'autre, raccourcis de frappe.
public struct MathEditor: Equatable, Sendable {
    public var item: MathItem
    public private(set) var cell: MathCellID
    public private(set) var caret: Int

    public init?(_ item: MathItem, at cell: MathCellID? = nil) {
        guard item.isEditable, let first = MathLayout(item).cells.first(where: {
            // On commence dans la fraction, pas dans le texte vide qui la précède.
            if item.kind == .expression, case let .part(i, _) = $0.id { return !item.isBlank || item.parts[i].kind != .text }
            return true
        }) else { return nil }
        self.item = item
        self.cell = cell ?? first.id
        caret = 0
        caret = item[self.cell].count
    }

    private var isDigitCell: Bool {
        if case .cell = cell { return item.isOperation }
        return false
    }

    public mutating func go(to id: MathCellID, caret: Int? = nil) {
        cell = id
        self.caret = min(caret ?? .max, item[id].count)
    }

    /// Après une annulation, la case peut ne plus exister.
    public mutating func replace(_ item: MathItem) {
        self.item = item
        let ids = MathLayout(item).cells.map(\.id)
        if !ids.contains(cell), let first = ids.first { cell = first }
        caret = min(caret, item[cell].count)
    }

    // MARK: Frappe

    public mutating func insert(_ text: String) {
        for character in text { insert(character) }
    }

    private mutating func insert(_ typed: Character) {
        let c: Character = switch typed { case "*": "×"; case ".": ","; default: typed }
        switch cell {
        case .number:
            guard c.isASCII && c.isNumber || c == "," && !item[cell].contains(",") else { return }
            put(c)
        case let .cell(row, column) where item.isOperation:
            let old = item[cell]
            if c == "," { // la virgule se pose à droite du chiffre de la case
                item[cell] = old.contains(",") ? old.replacingOccurrences(of: ",", with: "") : old + ","
            } else if c.isASCII, c.isNumber {
                item[cell] = String(c) + (old.contains(",") ? "," : "")
                advance(row, column)
            }
        case let .part(i, _) where item.parts[i].kind == .text && c == "/": makeFraction(i)
        case let .part(i, _) where item.parts[i].kind == .text && c == "^": insertPart(.power)
        default:
            if !c.isNewline { put(c) }
        }
    }

    private mutating func put(_ c: Character) {
        var value = item[cell]
        value.insert(c, at: value.index(value.startIndex, offsetBy: caret))
        item[cell] = value
        caret += 1
    }

    /// On pose de droite à gauche ; dans une division, de gauche à droite. Après une retenue, retour au résultat.
    private mutating func advance(_ row: Int, _ column: Int) {
        let next: MathCellID = row == MathItem.carryRow && item.kind != .division
            ? .cell(MathItem.resultRow, column) : .cell(row, column + 1)
        if MathLayout(item).cells.contains(where: { $0.id == next }) { go(to: next) }
    }

    /// « 3/ » devient une fraction dont 3 est le haut.
    private mutating func makeFraction(_ i: Int) {
        let text = item.parts[i].values[0]
        let before = String(text.prefix(caret)), after = String(text.dropFirst(caret))
        var start = before.endIndex
        if before.last == ")" {
            var depth = 0
            while start > before.startIndex {
                start = before.index(before: start)
                if before[start] == ")" { depth += 1 } else if before[start] == "(" { depth -= 1 }
                if depth == 0 { break }
            }
        } else {
            while start > before.startIndex, before[before.index(before: start)].isLetter
                    || before[before.index(before: start)].isNumber || before[before.index(before: start)] == "," {
                start = before.index(before: start)
            }
        }
        var top = String(before[start...])
        if top.hasPrefix("("), top.hasSuffix(")") { top = String(top.dropFirst().dropLast()) }
        item.parts.replaceSubrange(i...i, with: [
            MathPart(.text, String(before[..<start])), MathPart(.fraction, top, ""), MathPart(.text, after),
        ])
        go(to: .part(i + 1, top.isEmpty ? 0 : 1))
    }

    /// Ajoute une fraction, une puissance ou une racine à l'endroit du curseur.
    public mutating func insertPart(_ kind: MathPart.Kind) {
        guard item.kind == .expression, case let .part(current, _) = cell else { return }
        var i = current
        if item.parts[i].kind != .text { // depuis une fraction : on ajoute juste après
            i += 1
            go(to: .part(i, 0), caret: 0)
        }
        let text = item.parts[i].values[0]
        item.parts.replaceSubrange(i...i, with: [
            MathPart(.text, String(text.prefix(caret))), MathPart(kind), MathPart(.text, String(text.dropFirst(caret))),
        ])
        go(to: .part(i + 1, 0))
    }

    public mutating func deleteBackward() {
        if isDigitCell, case let .cell(row, column) = cell {
            if item[cell].isEmpty, MathLayout(item).cells.contains(where: { $0.id == .cell(row, column - 1) }) {
                go(to: .cell(row, column - 1))
            }
            item[cell] = ""
            caret = 0
            return
        }
        if caret > 0 {
            var value = item[cell]
            value.remove(at: value.index(value.startIndex, offsetBy: caret - 1))
            item[cell] = value
            caret -= 1
            return
        }
        guard case let .part(i, field) = cell else { return }
        if item.parts[i].kind == .text {
            if i > 0 { go(to: .part(i - 1, item.parts[i - 1].values.count - 1)) }
        } else if item.parts[i].values.allSatisfy(\.isEmpty) {
            let left = item.parts[i - 1].values[0]
            item.parts.replaceSubrange((i - 1)...(i + 1), with: [MathPart(.text, left + item.parts[i + 1].values[0])])
            go(to: .part(i - 1, 0), caret: left.count)
        } else if field > 0 {
            go(to: .part(i, field - 1))
        }
    }

    // MARK: Déplacements

    /// Touche Tab. Renvoie `false` à la dernière case.
    @discardableResult
    public mutating func next(_ step: Int = 1) -> Bool {
        let ids = MathLayout(item).cells.map(\.id)
        guard let index = ids.firstIndex(of: cell), ids.indices.contains(index + step) else { return false }
        go(to: ids[index + step])
        return true
    }

    public mutating func move(dx: Int, dy: Int) {
        if dx != 0, !isDigitCell, (0...item[cell].count).contains(caret + dx) {
            caret += dx
            return
        }
        let cells = MathLayout(item).cells
        guard let current = cells.first(where: { $0.id == cell })?.rect else { return }
        let best = cells.filter { $0.id != cell }.compactMap { c -> (MathCellID, CGFloat)? in
            let x = c.rect.midX - current.midX, y = c.rect.midY - current.midY
            let along = dx != 0 ? x * CGFloat(dx) : y * CGFloat(dy)
            guard along > 1 else { return nil }
            return (c.id, along + 2 * abs(dx != 0 ? y : x))
        }.min { $0.1 < $1.1 }
        if let best { go(to: best.0, caret: dx > 0 ? 0 : nil) }
    }

    /// Place le curseur là où l'élève clique. `point` est relatif au cadre de l'objet.
    public mutating func click(_ point: CGPoint) -> Bool {
        guard let id = Self.cell(at: point, in: item) else { return false }
        let carets = MathLayout(item).cells.first { $0.id == id.id }?.carets ?? []
        let nearest = carets.indices.min { abs(carets[$0] - point.x) < abs(carets[$1] - point.x) }
        go(to: id.id, caret: nearest)
        return true
    }

    public static func cell(at point: CGPoint, in item: MathItem) -> (id: MathCellID, rect: CGRect)? {
        // Petites cases : on accepte un clic juste à côté.
        MathLayout(item).cells
            .map { (cell: $0, distance: max(max($0.rect.minX - point.x, point.x - $0.rect.maxX), max($0.rect.minY - point.y, point.y - $0.rect.maxY))) }
            .filter { $0.distance <= 4 }
            .min { $0.distance < $1.distance }
            .map { ($0.cell.id, $0.cell.rect) }
    }
}
