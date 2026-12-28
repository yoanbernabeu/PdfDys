import CoreGraphics
import Foundation

/// Décide quand prendre la photo toute seule : feuille bien cadrée et immobile, une seule fois par feuille.
struct AutoShutter {
    static let hold: TimeInterval = 0.8
    private var goodSince: Date?
    private var missingSince: Date?
    private var taken: [CGPoint]?

    /// Une photo de cette feuille vient d'être faite.
    var isDone: Bool { taken != nil }

    /// - Returns: `true` au moment de déclencher.
    mutating func update(corners: [CGPoint]?, isGood: Bool, at now: Date = Date()) -> Bool {
        if let corners {
            missingSince = nil
            // La feuille a franchement changé de place : c'est la suivante.
            if let taken, zip(taken, corners).allSatisfy({ hypot($0.x - $1.x, $0.y - $1.y) > 0.15 }) { self.taken = nil }
        } else {
            let since = missingSince ?? now
            missingSince = since
            if now.timeIntervalSince(since) >= 0.5 { taken = nil }
        }
        guard isGood, taken == nil else { goodSince = nil; return false }
        let since = goodSince ?? now
        goodSince = since
        return now.timeIntervalSince(since) >= Self.hold
    }

    mutating func didShoot(_ corners: [CGPoint]?) {
        taken = corners
        goodSince = nil
    }

    mutating func rearm() { self = AutoShutter() }
}
