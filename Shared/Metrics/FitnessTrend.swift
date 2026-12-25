import Foundation

/// Évolution de la condition physique sur six semaines : moyenne des deux dernières semaines
/// connues comparée à celle des semaines situées cinq à huit semaines plus tôt.
public struct FitnessTrend: Sendable, Equatable {
    public enum Direction: String, Sendable { case rising = "En progrès", steady = "Stable", falling = "En baisse" }

    public let value: Double
    /// Écart en points de VO₂max efficace.
    public let change: Double
    public let direction: Direction

    public init?(_ points: [AerobicTrend.Point], now: Date = Date()) {
        let week = 7 * 86_400.0
        func mean(_ range: Range<Double>) -> Double? {
            let values = points.filter { range.contains(now.timeIntervalSince($0.date) / week) && $0.value.isFinite }.map(\.value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        guard let recent = mean(-0.01..<3), let former = mean(5..<9), former > 0 else { return nil }
        value = recent
        change = recent - former
        direction = abs(change) < former * 0.015 ? .steady : change > 0 ? .rising : .falling
    }
}
