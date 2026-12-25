import Foundation

/// Moyennes pondérées par le temps sur des fenêtres quelconques, sans relire la série.
/// Mêmes règles que `RunningMath.covered_statistics` : chaque valeur est tenue jusqu'à
/// la suivante si l'intervalle est fiable, les pauses et les trous sont exclus.
public struct CoveredIntegral: Sendable {
    private var starts: [Double] = []
    private var ends: [Double] = []
    private var values: [Double] = []
    /// Cumuls au début de chaque intervalle.
    private var areas: [Double] = []
    private var covered: [Double] = []

    public init(_ samples: [MetricSample], start: Date, end: Date, pauses: [PauseInterval] = [],
                maxGap: TimeInterval = 30, valid: ClosedRange<Double> = 0...Double.greatestFiniteMagnitude) {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 2, end > start else { return }
        let stops = pauses.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var pause = 0
        var area = 0.0, seconds = 0.0
        func add(_ from: Date, _ to: Date, _ value: Double) {
            let length = to.timeIntervalSince(from)
            guard length > 0 else { return }
            starts.append(from.timeIntervalSinceReferenceDate)
            ends.append(to.timeIntervalSinceReferenceDate)
            values.append(value)
            areas.append(area)
            covered.append(seconds)
            area += value * length
            seconds += length
        }
        for index in 0..<(sorted.count - 1) {
            let current = sorted[index], next = sorted[index + 1]
            let gap = next.timestamp.timeIntervalSince(current.timestamp)
            guard current.value.isFinite, valid.contains(current.value), gap > 0, gap <= maxGap else { continue }
            var lower = max(start, current.timestamp)
            let upper = min(end, next.timestamp)
            guard upper > lower else { continue }
            while pause < stops.count && stops[pause].end <= lower { pause += 1 }
            var cursor = pause
            while cursor < stops.count && stops[cursor].start < upper {
                add(lower, min(upper, stops[cursor].start), current.value)
                lower = max(lower, stops[cursor].end)
                cursor += 1
            }
            add(lower, upper, current.value)
        }
    }

    public var isEmpty: Bool { starts.isEmpty }
    public var totalSeconds: Double { (covered.last ?? 0) + (starts.last.map { ends[ends.count - 1] - $0 } ?? 0) }

    private func cumulative(_ time: Double) -> (area: Double, seconds: Double) {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return (0, 0) }
        let index = low - 1
        let inside = min(time, ends[index]) - starts[index]
        return (areas[index] + inside * values[index], covered[index] + inside)
    }

    /// Moyenne et secondes réellement mesurées entre deux instants.
    public func mean(_ from: Date, _ to: Date) -> (value: Double, seconds: Double)? {
        guard to > from, !isEmpty else { return nil }
        let a = cumulative(from.timeIntervalSinceReferenceDate), b = cumulative(to.timeIntervalSinceReferenceDate)
        let seconds = b.seconds - a.seconds
        guard seconds > 0 else { return nil }
        return ((b.area - a.area) / seconds, seconds)
    }

    /// Plus forte valeur tenue dans la fenêtre.
    public func maximum(_ from: Date, _ to: Date) -> Double? {
        let lower = from.timeIntervalSinceReferenceDate, upper = to.timeIntervalSinceReferenceDate
        var result: Double?
        for index in starts.indices where ends[index] > lower && starts[index] < upper {
            result = max(result ?? values[index], values[index])
        }
        return result
    }

    /// Secondes passées à chaque valeur entière (histogramme indépendant des réglages).
    public var histogram: [Int: Double] {
        var result: [Int: Double] = [:]
        for index in starts.indices { result[Int(values[index].rounded()), default: 0] += ends[index] - starts[index] }
        return result
    }
}
