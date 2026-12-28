import Foundation

/// Une version à points (« 0.3.0 », « v0.3.0 »), comparée nombre par nombre.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]

    public init?(_ string: String) {
        let parts = (string.hasPrefix("v") ? String(string.dropFirst()) : string)
            .split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.allSatisfy({ $0 != nil }) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    private func compared(to other: AppVersion) -> Int {
        for i in 0..<max(parts.count, other.parts.count) {
            let a = i < parts.count ? parts[i] : 0, b = i < other.parts.count ? other.parts[i] : 0
            if a != b { return a - b }
        }
        return 0
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.compared(to: b) < 0 }
    public static func == (a: AppVersion, b: AppVersion) -> Bool { a.compared(to: b) == 0 }
}

/// La dernière version publiée sur GitHub.
public struct Release: Equatable, Sendable {
    public let version: AppVersion
    public let zip: URL
    public let page: URL

    /// Vide si la version n'est pas définitive, ou si son zip n'est pas encore en ligne.
    public init?(json: Data) {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String, html_url: URL, draft: Bool?, prerelease: Bool?, assets: [Asset]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: json), answer.draft != true, answer.prerelease != true,
              let version = AppVersion(answer.tag_name),
              let asset = answer.assets.first(where: { $0.name == "PdfDys-\(version).zip" }) else { return nil }
        (self.version, zip, page) = (version, asset.browser_download_url, answer.html_url)
    }
}

public enum UpdateCheck {
    static let address = URL(string: "https://api.github.com/repos/yoanbernabeu/PdfDys/releases/latest")!

    /// Au plus une vérification automatique par jour. Une date dans le futur veut dire que l'horloge a changé.
    public static func isDue(last: Date?, now: Date = .now) -> Bool {
        last.map { now.timeIntervalSince($0) >= 24 * 3600 || $0 > now } ?? true
    }

    /// Une simple lecture : rien n'est envoyé sur l'élève ni sur ses fiches.
    public static func latest() async throws -> Release? {
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return Release(json: data)
    }
}
