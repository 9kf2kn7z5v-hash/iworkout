import Foundation

/// Axe commun des graphiques de course (IW-UI-01-C04 §3) :
/// distance cumulée réelle (km) ou temps écoulé depuis le début de la séance.
/// Jamais d'association fictive entre les deux : chaque série porte ses deux
/// abscisses réelles et l'axe affiché choisit celle qui est mesurée.
public enum MetricChartAxis: String, CaseIterable, Codable, Sendable, Identifiable {
    case distance
    case time

    public var id: String { rawValue }

    public var label: String {
        if self == .distance {
            return tr("Distance")
        }
        return tr("Temps")
    }
}

/// Point préparé pour le composant IWMetricChart : abscisses réelles
/// (temps écoulé et km cumulés) + valeur de la métrique.
public struct MetricChartPoint: Identifiable, Sendable, Equatable {
    public let id: Int
    /// Temps écoulé depuis le début de la séance, en secondes.
    public let elapsedSeconds: TimeInterval
    /// Distance cumulée réelle en km (nil si la série de distance est indisponible).
    public let km: Double?
    public let value: Double

    public init(id: Int, elapsedSeconds: TimeInterval, km: Double?, value: Double) {
        self.id = id
        self.elapsedSeconds = elapsedSeconds
        self.km = km
        self.value = value
    }
}

/// Segment continu d'une série : la courbe est interrompue entre deux segments
/// (données absentes, pause, trou de mesure) — jamais reliées par une ligne fictive.
public struct MetricChartSegment: Identifiable, Sendable, Equatable {
    public let id: Int
    public let points: [MetricChartPoint]

    public init(id: Int, points: [MetricChartPoint]) {
        self.id = id
        self.points = points
    }
}

/// Préparation des séries pour le système de graphiques commun (pure et testable).
public enum MetricChartSeries {

    /// Écart temporel au-delà duquel la série est considérée rompue (données absentes).
    public static let timeGapThreshold: TimeInterval = 90
    /// Écart de distance au-delà duquel la série est considérée rompue (données absentes).
    public static let distanceGapThresholdKm: Double = 0.2

    /// Prépare les points d'une série graphique : temps écoulé depuis le début
    /// de la séance + km cumulés réels (déjà portés par les points préparés).
    public static func prepare(_ points: [ChartSeriesPoint], sessionStart: Date) -> [MetricChartPoint] {
        var result: [MetricChartPoint] = []
        for point in points {
            let elapsed = max(0, point.timestamp.timeIntervalSince(sessionStart))
            result.append(MetricChartPoint(id: point.id, elapsedSeconds: elapsed, km: point.km, value: point.value))
        }
        return result
    }

    /// Découpe la série en segments continus selon l'axe sélectionné.
    /// En mode distance, les points sans km réel sont écartés (jamais d'abscisse inventée).
    public static func segments(_ points: [MetricChartPoint], axis: MetricChartAxis, pauses: [ClosedRange<Double>] = []) -> [MetricChartSegment] {
        var ordered: [MetricChartPoint] = []
        if axis == .distance {
            for point in points {
                if point.km?.isFinite == true, point.value.isFinite, point.elapsedSeconds.isFinite {
                    ordered.append(point)
                }
            }
            ordered.sort {
                if $0.km == $1.km { return $0.elapsedSeconds < $1.elapsedSeconds }
                return ($0.km ?? 0) < ($1.km ?? 0)
            }
        } else {
            ordered = points.filter { $0.value.isFinite && $0.elapsedSeconds.isFinite }.sorted { $0.elapsedSeconds < $1.elapsedSeconds }
        }
        // Seuil effectif : le seuil absolu de l'axe, relevé quand l'écart
        // d'échantillonnage normal de la série le dépasse (ex. cadence en
        // fenêtres de 60 s : ~180 m entre deux points à allure de course —
        // le seuil fixe de 0,2 km romprait la courbe à tort).
        let threshold = break_threshold(ordered: ordered, axis: axis)
        var result: [MetricChartSegment] = []
        var current: [MetricChartPoint] = []
        var previous: MetricChartPoint?
        for point in ordered {
            if pauses.contains(where: { $0.contains(point.elapsedSeconds) && point.elapsedSeconds < $0.upperBound }) {
                flush_segment(&result, &current)
                previous = nil
                continue
            }
            if let previous {
                let gap = axis_gap(previous: previous, current: point, axis: axis)
                let timeGap = point.elapsedSeconds - previous.elapsedSeconds
                // Rupture uniquement au-delà du seuil effectif (écart normal
                // d'échantillonnage conservé dans le même segment).
                let crossesPause = pauses.contains {
                    previous.elapsedSeconds < $0.upperBound && point.elapsedSeconds > $0.lowerBound
                }
                if gap > threshold || timeGap > timeGapThreshold || crossesPause {
                    flush_segment(&result, &current)
                }
            }
            current.append(point)
            previous = point
        }
        flush_segment(&result, &current)
        return result
    }

    /// Seuil de rupture effectif selon l'axe : le seuil absolu, majoré de 2,5
    /// fois l'écart d'échantillonnage typique (percentile 25 des écarts
    /// successifs) pour ne pas rompre une série dont le pas normal dépasse le
    /// seuil fixe. Un trou réel (pause, coupure GPS) reste bien plus grand.
    private static func break_threshold(ordered: [MetricChartPoint], axis: MetricChartAxis) -> Double {
        var result = gap_threshold(axis)
        if axis == .distance && ordered.count > 2 {
            var gaps: [Double] = []
            for index in 1..<ordered.count {
                if let a = ordered[index - 1].km, let b = ordered[index].km {
                    let gap = b - a
                    if gap > 0 {
                        gaps.append(gap)
                    }
                }
            }
            if gaps.count > 1 {
                let sortedGaps = gaps.sorted()
                let typicalIndex = (sortedGaps.count - 1) * 25 / 100
                let typicalGap = sortedGaps[typicalIndex]
                result = max(result, typicalGap * 2.5)
            }
        }
        return result
    }

    /// Point réellement tracé le plus proche, sans sélection dans un trou.
    public static func nearest_point(_ x: Double, segments: [MetricChartSegment], axis: MetricChartAxis) -> MetricChartPoint? {
        guard x.isFinite else { return nil }
        var best: MetricChartPoint?
        var distance = Double.infinity
        for segment in segments {
            let points = segment.points
            guard let first = points.first, let last = points.last,
                  let lower = x_value(first, axis: axis), let upper = x_value(last, axis: axis),
                  x >= lower, x <= upper else { continue }
            var lo = 0
            var hi = points.count - 1
            while lo < hi {
                let mid = lo + (hi - lo) / 2
                if (x_value(points[mid], axis: axis) ?? .infinity) < x { lo = mid + 1 }
                else { hi = mid }
            }
            for index in [max(0, lo - 1), lo] {
                let point = points[index]
                if let px = x_value(point, axis: axis), abs(px - x) < distance {
                    best = point
                    distance = abs(px - x)
                }
            }
        }
        return best
    }

    /// Les mesures isolées sont sélectionnables près de leur abscisse.
    /// Les trous entre deux séries ne sont jamais interpolés.
    public static func display_point(_ x: Double, segments: [MetricChartSegment], axis: MetricChartAxis,
                                     singletonTolerance: Double) -> MetricChartPoint? {
        if let point = nearest_point(x, segments: segments, axis: axis) { return point }
        guard x.isFinite, singletonTolerance > 0 else { return nil }
        return segments.filter { $0.points.count == 1 }.compactMap { $0.points.first }
            .compactMap { point -> (MetricChartPoint, Double)? in
                guard let px = x_value(point, axis: axis), abs(px - x) <= singletonTolerance else { return nil }
                return (point, abs(px - x))
            }.min { $0.1 < $1.1 }?.0
    }

    /// Abscisse d'un point dans l'unité de l'axe (km ou secondes).
    public static func x_value(_ point: MetricChartPoint, axis: MetricChartAxis) -> Double? {
        if axis == .distance {
            return point.km
        }
        return point.elapsedSeconds
    }

    /// Durée totale de l'axe temps : le plus grand temps écoulé mesuré, borné
    /// en dessous par la durée active (domaine jamais plus court que la séance).
    public static func total_elapsed_seconds(points: [MetricChartPoint], activeDuration: TimeInterval) -> TimeInterval {
        var result = activeDuration
        for point in points {
            if point.elapsedSeconds > result {
                result = point.elapsedSeconds
            }
        }
        return result
    }

    // MARK: - Internes

    /// Seuil de rupture selon l'axe (temps : 90 s ; distance : 0,2 km).
    private static func gap_threshold(_ axis: MetricChartAxis) -> Double {
        var result = timeGapThreshold
        if axis == .distance {
            result = distanceGapThresholdKm
        }
        return result
    }

    private static func axis_gap(previous: MetricChartPoint, current: MetricChartPoint, axis: MetricChartAxis) -> Double {
        var gap = 0.0
        if axis == .distance {
            if let a = previous.km, let b = current.km {
                gap = b - a
            }
        } else {
            gap = current.elapsedSeconds - previous.elapsedSeconds
        }
        return gap
    }

    private static func flush_segment(_ result: inout [MetricChartSegment], _ current: inout [MetricChartPoint]) {
        if !current.isEmpty {
            result.append(MetricChartSegment(id: result.count, points: current))
        }
        current = []
    }
}

/// Graduations adaptées à la durée ou à la distance de la séance.
public enum WorkoutChartTicks {
    public static func values(total: Double, distance: Bool) -> [Double] {
        guard total.isFinite, total > 0 else { return [0] }
        let target = total / 4
        let steps: [Double] = distance
            ? [0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 50, 100, 200]
            : [1, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400, 28800]
        let step = steps.min { abs(log($0 / target)) < abs(log($1 / target)) } ?? max(target, 1)
        let count = min(5, Int(total / step))
        var ticks = (0...count).map { Double($0) * step }
        // Les deux extrémités restent visibles, même lorsque le dernier pas
        // régulier est proche de la distance finale.
        if let last = ticks.last, last < total {
            if total - last < step * 0.6 && ticks.count > 1 {
                ticks[ticks.count - 1] = total
            } else {
                ticks.append(total)
            }
        }
        return ticks
    }
}
