import CoreGraphics
import Foundation

public struct MathPart: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, fraction, power, root }
    public var kind: Kind
    /// Une valeur par case : deux pour une fraction (haut, bas), une sinon.
    public var values: [String]

    public init(_ kind: Kind, _ values: String...) {
        self.kind = kind
        self.values = values.isEmpty ? Array(repeating: "", count: kind == .fraction ? 2 : 1) : values
    }
}

/// Désigne une case à remplir.
public enum MathCellID: Hashable, Sendable {
    case part(Int, Int)
    /// Nombre d'une opération posée. Division : dividende, diviseur, quotient.
    case number(Int)
    /// Case d'une grille (ligne, colonne). Dans une opération, la colonne est le rang : 0 pour les unités.
    case cell(Int, Int)
}

/// Un objet de mathématiques : l'app aligne et trace, elle ne calcule jamais.
public struct MathItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case expression, addition, subtraction, multiplication, division, table, axes, numberLine
    }

    public static let carryRow = 0, resultRow = 99

    public var id: UUID
    public var page: Int
    public var kind: Kind
    public var x: CGFloat
    /// Ligne de base de la première ligne.
    public var baseline: CGFloat
    public var size: CGFloat
    public var ink: Ink
    public var parts: [MathPart] = []
    public var numbers: [String] = []
    public var cells: [String: String] = [:]
    /// Tableau : lignes et colonnes. Droite graduée : partage de l'unité et longueur. Repère : étendue.
    public var rows = 0
    public var columns = 0
    /// Première graduation d'une droite.
    public var origin = 0
    /// Valeur d'une graduation : 100 pour une frise par siècles. `nil` vaut 1.
    public var step: Int?

    public init(id: UUID = UUID(), page: Int, kind: Kind, x: CGFloat, baseline: CGFloat, size: CGFloat = 14,
                ink: Ink = .blue, part: MathPart.Kind = .fraction) {
        (self.id, self.page, self.kind, self.x, self.baseline, self.size, self.ink) = (id, page, kind, x, baseline, size, ink)
        switch kind {
        case .expression: parts = [MathPart(.text), MathPart(part), MathPart(.text)]
        case .addition, .subtraction, .multiplication: numbers = ["", ""]
        case .division: numbers = ["", "", ""]
        case .table: (rows, columns) = (2, 4)
        case .axes: columns = 5
        case .numberLine: (rows, columns) = (1, 10)
        }
    }

    public var isEditable: Bool { kind != .axes && kind != .numberLine }
    public var isOperation: Bool { [.addition, .subtraction, .multiplication, .division].contains(kind) }
    public var isBlank: Bool { kind == .expression && parts.allSatisfy { $0.values.allSatisfy(\.isEmpty) } }

    public subscript(id: MathCellID) -> String {
        get {
            switch id {
            case let .part(i, f): parts[i].values[f]
            case let .number(i): numbers[i]
            case let .cell(r, c): cells["\(r),\(c)"] ?? ""
            }
        }
        set {
            switch id {
            case let .part(i, f): parts[i].values[f] = newValue
            case let .number(i): numbers[i] = newValue
            case let .cell(r, c): cells["\(r),\(c)"] = newValue.isEmpty ? nil : newValue
            }
        }
    }

    func usedCells() -> [(row: Int, column: Int)] {
        cells.keys.compactMap {
            let p = $0.split(separator: ",").compactMap { Int($0) }
            return p.count == 2 ? (p[0], p[1]) : nil
        }
    }

    // MARK: Réglages

    public enum Option: Equatable, Sendable {
        case addNumber, removeNumber, addColumn, removeColumn, addRow, removeRow, longer, shorter, shiftLeft, shiftRight, split, step, quadrant
    }

    public var options: [Option] {
        switch kind {
        case .addition: [.addNumber, .removeNumber]
        case .table: [.addColumn, .removeColumn, .addRow, .removeRow]
        case .axes: [.longer, .shorter, .quadrant]
        case .numberLine: [.longer, .shorter, .shiftLeft, .shiftRight, .split, .step]
        default: []
        }
    }

    public mutating func apply(_ option: Option) {
        switch option {
        case .addNumber: if numbers.count < 5 { numbers.append("") }
        case .removeNumber: if numbers.count > 2 { numbers.removeLast() }
        case .addColumn: columns = min(columns + 1, 12)
        case .removeColumn: columns = max(columns - 1, 1); trim()
        case .addRow: rows = min(rows + 1, 15)
        case .removeRow: rows = max(rows - 1, 1); trim()
        case .longer: columns = min(columns + 1, kind == .axes ? 10 : 30)
        case .shorter: columns = max(columns - 1, kind == .axes ? 2 : 1)
        case .shiftLeft: origin -= 1
        case .shiftRight: origin += 1
        case .quadrant: rows = rows == 0 ? 1 : 0
        case .step:
            let choices = [1, 2, 5, 10, 50, 100, 500, 1000]
            let old = step ?? 1
            let new = choices[((choices.firstIndex(of: old) ?? 0) + 1) % choices.count]
            origin = Int((Double(origin * old) / Double(new)).rounded(.down)) // on reste autour des mêmes valeurs
            step = new
        case .split:
            let choices = [1, 2, 3, 4, 5, 10]
            rows = choices[((choices.firstIndex(of: rows) ?? 0) + 1) % choices.count]
        }
    }

    private mutating func trim() {
        for (r, c) in usedCells() where r >= rows || c >= columns { cells["\(r),\(c)"] = nil }
    }
}
