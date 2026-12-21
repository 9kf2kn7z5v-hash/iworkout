import Foundation

/// Intervalle de pause enregistré pendant une séance.
public struct PauseInterval: Codable, Hashable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// Durée effective de la pause en secondes (jamais négative).
    public var duration: TimeInterval {
        let raw = end.timeIntervalSince(start)
        if raw < 0 {
            return 0
        }
        return raw
    }
}
