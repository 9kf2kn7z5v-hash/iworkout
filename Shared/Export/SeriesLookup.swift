import Foundation

/// Lecture rapide d'une série de mesures à un instant donné, par dichotomie.
/// Une sortie longue compte des milliers de points : tout relire pour chacun bloquait l'export.
struct SeriesLookup: Sendable {
    private let samples: [MetricSample]

    init(_ source: [MetricSample]) {
        let ordered = zip(source, source.dropFirst()).allSatisfy { $0.timestamp <= $1.timestamp }
        samples = ordered ? source : source.sorted { $0.timestamp < $1.timestamp }
    }

    /// Rang de la première mesure à cet instant ou après.
    private func index(from time: Date) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].timestamp < time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Mesure la plus proche, ou rien si elle est trop loin.
    func nearest(to time: Date, within tolerance: TimeInterval) -> Double? {
        let after = index(from: time)
        var best: (gap: TimeInterval, value: Double)?
        for i in [after - 1, after] where samples.indices.contains(i) {
            let gap = abs(samples[i].timestamp.timeIntervalSince(time))
            if gap <= tolerance, gap <= best?.gap ?? .infinity { best = (gap, samples[i].value) }
        }
        return best?.value
    }

    /// Valeur entre les deux mesures voisines ; au-delà des bords, la première ou la dernière.
    func interpolated(at time: Date) -> Double? {
        guard let first = samples.first, let last = samples.last else { return nil }
        if time <= first.timestamp { return first.value }
        if time >= last.timestamp { return last.value }
        let after = index(from: time), a = samples[after - 1], b = samples[after]
        let span = b.timestamp.timeIntervalSince(a.timestamp)
        guard span > 0 else { return b.value }
        return a.value + (b.value - a.value) * time.timeIntervalSince(a.timestamp) / span
    }
}
