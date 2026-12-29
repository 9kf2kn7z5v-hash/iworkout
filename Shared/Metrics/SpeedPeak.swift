import Foundation

/// Vitesse maximale tenue pendant une séance.
public enum SpeedPeak {
    /// Santé livre la distance par paquets irréguliers : sur 5 secondes, deux paquets rapprochés donnaient
    /// près de 22 km/h à un coureur qui n'en dépassait pas 15.
    public static let windowSeconds: TimeInterval = 20
    /// 54 km/h : au-delà, c'est un saut de mesure.
    static let plausible = 0.1...15.0

    /// Capteur de vitesse de la montre d'abord, distance sur 20 secondes sinon.
    public static func max_kmh(speeds: [MetricSample], distances: [MetricSample], pauses: [PauseInterval] = []) -> Double? {
        if let measured = speeds.map(\.value).filter(plausible.contains).max() { return measured * 3.6 }
        var best: Double?, first = 0
        for i in distances.indices {
            // La fenêtre la plus courte qui dure au moins 20 secondes.
            while first + 1 < i, distances[i].timestamp.timeIntervalSince(distances[first + 1].timestamp) >= windowSeconds { first += 1 }
            let a = distances[first], b = distances[i], seconds = b.timestamp.timeIntervalSince(a.timestamp)
            guard seconds >= windowSeconds, !pauses.contains(where: { $0.start < b.timestamp && $0.end > a.timestamp }) else { continue }
            let speed = (b.value - a.value) / seconds
            if plausible.contains(speed) { best = max(best ?? 0, speed) }
        }
        return best.map { $0 * 3.6 }
    }
}
