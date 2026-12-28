import Foundation
import PDFKit

/// L'élève. Ces informations restent sur le Mac.
public struct Profile: Codable, Equatable, Sendable {
    public enum Field: Sendable { case firstName, lastName, fullName, className, date }

    public var firstName: String
    public var lastName: String
    public var className: String

    public init(firstName: String = "", lastName: String = "", className: String = "") {
        self.firstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.className = className.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { firstName.isEmpty && lastName.isEmpty && className.isEmpty }

    private func joined(_ parts: String..., by separator: String) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: separator)
    }

    public var fullName: String { joined(firstName, lastName, by: " ") }

    /// Valeurs à proposer, la plus probable en premier.
    public func suggestions(for field: Field?, today: Date = .now) -> [String] {
        let french = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let shortDate = today.formatted(french.day(.twoDigits).month(.twoDigits).year())
        if field == .date { return [shortDate, today.formatted(french.day().month(.wide).year())] }

        let likely: String? = switch field {
        case .firstName: firstName
        case .lastName: lastName
        case .fullName: fullName
        case .className: className
        case .date, nil: nil
        }
        var result: [String] = []
        for value in [likely ?? "", fullName, firstName, lastName, className] where !value.isEmpty && !result.contains(value) {
            result.append(value)
        }
        // Étiquette inconnue (un scan, par exemple) : la date peut aussi servir.
        if field == nil { result.append(shortDate) }
        return result
    }

    /// Exemple : « Martin Léa - 4e B - Le présent.pdf ».
    public func fileName(title: String, subject: String? = nil) -> String {
        let name = isEmpty ? "\(title) - complété"
            : joined(joined(lastName, firstName, by: " "), className, subject ?? "", title, by: " - ")
        // Caractères interdits ou gênants sur macOS, Windows et les ENT.
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\n")).joined(separator: "-")
        return safe + ".pdf"
    }
}

extension Profile.Field {
    /// Étiquettes reconnues, sans accents ni majuscules. Les plus précises d'abord.
    private static let labels: [(pattern: String, field: Profile.Field)] = [
        (#"nom\s*(?:et|,|/|-|&)?\s*prenoms?"#, .fullName),
        (#"prenoms?\s*(?:et|,|/|-|&)?\s*nom"#, .fullName),
        (#"prenoms? de l['’]\s?eleve"#, .firstName),
        (#"(?:nom de l['’]\s?)?eleve"#, .fullName),
        (#"nom de famille"#, .lastName),
        (#"prenoms?"#, .firstName),
        (#"nom"#, .lastName),
        (#"classe"#, .className),
        (#"date"#, .date),
    ]

    /// Reconnaît l'étiquette qui précède un trou : « Nom : », « Classe ..... », « Cl. ».
    /// Sans ponctuation, il faut qu'il n'y ait que des étiquettes, comme dans les cases d'un en-tête.
    public init?(label text: String) {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
        let any = Self.labels.map { "(\($0.pattern))" }.joined(separator: "|")
        let whole = NSRange(plain.startIndex..., in: plain)
        let onlyLabels = try! NSRegularExpression(pattern: #"^\s*(?:\b(?:\#(any))\b\s*)+$"#)
        let isHeader = onlyLabels.firstMatch(in: plain, range: whole) != nil
        let regex = try! NSRegularExpression(
            pattern: isHeader ? #"\b(?:\#(any)|(cl))\b"# : #"\b(?:\#(any)|(cl))\s*[:.…_]"#)
        guard let last = regex.matches(in: plain, range: whole).last,
              let group = (1..<last.numberOfRanges).first(where: { last.range(at: $0).location != NSNotFound })
        else { return nil }
        self = group <= Self.labels.count ? Self.labels[group - 1].field : .className // « Cl. »
    }

    /// Lit l'étiquette imprimée à gauche du clic. Sans texte (scan), renvoie `nil`.
    public init?(page: PDFPage, x: CGFloat, baseline: CGFloat) {
        guard page.rotation == 0 else { return nil }
        let box = page.bounds(for: .cropBox)
        let left = max(0, x - 260)
        let rect = CGRect(x: box.minX + left, y: box.maxY - baseline - 2, width: x - left, height: 9)
        guard let text = page.selection(for: rect)?.string else { return nil }
        self.init(label: text)
    }
}
