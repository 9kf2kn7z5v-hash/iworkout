import Foundation

/// Allures des deux moitiés d'une activité, calculées par distance depuis le tracé.
public struct HalfPaceSplit: Codable, Hashable, Sendable {
    /// Allure de la première moitié, en s/km.
    public let firstHalfPaceSecPerKm: Double
    /// Allure de la deuxième moitié, en s/km.
    public let secondHalfPaceSecPerKm: Double

    public init(firstHalfPaceSecPerKm: Double, secondHalfPaceSecPerKm: Double) {
        self.firstHalfPaceSecPerKm = firstHalfPaceSecPerKm
        self.secondHalfPaceSecPerKm = secondHalfPaceSecPerKm
    }

    /// Écart d'allure entre les deux moitiés, en s/km (2e moitié − 1re moitié).
    /// Positif si la deuxième moitié est plus lente, négatif si elle est plus rapide.
    public var splitSecPerKm: Double {
        secondHalfPaceSecPerKm - firstHalfPaceSecPerKm
    }

    /// Écart relatif de la deuxième moitié par rapport à la première, en % (nil si 1re moitié nulle).
    public var splitPercent: Double? {
        var result: Double?
        if firstHalfPaceSecPerKm > 0 {
            result = splitSecPerKm / firstHalfPaceSecPerKm * 100.0
        }
        return result
    }
}

/// Séries temporelles dérivées d'un tracé GPS, pour les graphiques du détail
/// (mêmes grandeurs que l'app Fitness : allure, altitude, distance, précision).
public enum TrackSeries {

    /// Allure en s/km à chaque point ayant une vitesse positive.
    public static func pace_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in points {
            if point.speedMs > 0 {
                let pace = 1000.0 / point.speedMs
                samples.append(MetricSample(timestamp: point.timestamp, value: pace))
            }
        }
        return samples
    }

    /// Allures fiables : écarte les points aberrants (arrêts, micro-coups GPS) dont
    /// l'allure sort de la plage [médiane / 3, médiane × 3].
    public static func filtered_pace_samples(from points: [GPSSample]) -> [MetricSample] {
        let raw = pace_samples(from: points)
        var result = raw
        if raw.count >= 3 {
            let values = raw.map { $0.value }
            if let median = RunningMath.median(values), median > 0 {
                let lowerBound = median / 3.0
                let upperBound = median * 3.0
                result = []
                for sample in raw {
                    if sample.value >= lowerBound, sample.value <= upperBound {
                        result.append(sample)
                    }
                }
            }
        }
        return result
    }

    /// Allure moyenne ajustée à la pente, en s/km (plat équivalent de l'effort réel).
    /// Modèle linéaire documenté : pour chaque segment, facteur d'effort = 1 − 4 × pente
    /// (pente bornée à ±20 %), cohérent avec la perte de vitesse observée en côte.
    /// Renvoie nil si le tracé ne couvre aucun segment exploitable.
    public static func grade_adjusted_pace_sec_per_km(from points: [GPSSample]) -> Double? {
        var result: Double?
        if points.count >= 2 {
            var totalDistance = 0.0
            var flatSeconds = 0.0
            var hasSegments = false
            for index in 1..<points.count {
                let previous = points[index - 1]
                let current = points[index]
                let seconds = current.timestamp.timeIntervalSince(previous.timestamp)
                let distance = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: current.latitude,
                    to_lon: current.longitude
                )
                if seconds > 0, distance > 0 {
                    hasSegments = true
                    totalDistance += distance
                    let grade = (current.altitude - previous.altitude) / distance
                    let clampedGrade = min(max(grade, -0.2), 0.2)
                    let effortFactor = 1.0 - 4.0 * clampedGrade
                    flatSeconds += seconds * effortFactor
                }
            }
            if hasSegments, totalDistance > 0, flatSeconds > 0 {
                result = flatSeconds / (totalDistance / 1000.0)
            }
        }
        return result
    }

    /// Altitude à chaque point dont la valeur est plausible (>= 0).
    public static func altitude_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in points {
            if point.altitude >= 0 {
                samples.append(MetricSample(timestamp: point.timestamp, value: point.altitude))
            }
        }
        return samples
    }

    /// Précision horizontale à chaque point dont la valeur est valide (> 0).
    public static func accuracy_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        for point in points {
            if point.horizontalAccuracy > 0 {
                samples.append(MetricSample(timestamp: point.timestamp, value: point.horizontalAccuracy))
            }
        }
        return samples
    }

    /// Distance cumulée (mètres) à chaque point, par haversine successifs.
    public static func cumulative_distance_samples(from points: [GPSSample]) -> [MetricSample] {
        var samples: [MetricSample] = []
        var total = 0.0
        for (index, point) in points.enumerated() {
            if index > 0 {
                let previous = points[index - 1]
                let segment = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: point.latitude,
                    to_lon: point.longitude
                )
                total += segment
            }
            samples.append(MetricSample(timestamp: point.timestamp, value: total))
        }
        return samples
    }

    /// Allures des deux moitiés de l'activité, scindées à la mi-distance du tracé.
    /// Renvoie nil si le tracé est trop court ou ne couvre aucune distance.
    public static func half_pace_split(from points: [GPSSample]) -> HalfPaceSplit? {
        var result: HalfPaceSplit?
        if points.count >= 2, let firstPoint = points.first, let lastPoint = points.last {
            var cumulative: [Double] = []
            var total = 0.0
            for (index, point) in points.enumerated() {
                if index > 0 {
                    let previous = points[index - 1]
                    total += RunningMath.haversine_meters(
                        from_lat: previous.latitude,
                        from_lon: previous.longitude,
                        to_lat: point.latitude,
                        to_lon: point.longitude
                    )
                }
                cumulative.append(total)
            }
            if total > 0 {
                let halfDistance = total / 2.0
                if let midTimestamp = midpoint_timestamp(points: points, cumulative: cumulative, target: halfDistance) {
                    let firstHalfSeconds = midTimestamp.timeIntervalSince(firstPoint.timestamp)
                    let secondHalfSeconds = lastPoint.timestamp.timeIntervalSince(midTimestamp)
                    let halfKilometers = halfDistance / 1000.0
                    if firstHalfSeconds > 0, secondHalfSeconds > 0 {
                        result = HalfPaceSplit(
                            firstHalfPaceSecPerKm: firstHalfSeconds / halfKilometers,
                            secondHalfPaceSecPerKm: secondHalfSeconds / halfKilometers
                        )
                    }
                }
            }
        }
        return result
    }

    /// Horodatage à la distance cible : interpolation linéaire dans le segment qui la franchit.
    private static func midpoint_timestamp(points: [GPSSample], cumulative: [Double], target: Double) -> Date? {
        var result: Date?
        for index in 1..<cumulative.count {
            if cumulative[index] >= target {
                let segmentStart = cumulative[index - 1]
                let segmentLength = cumulative[index] - segmentStart
                if segmentLength > 0 {
                    let fraction = (target - segmentStart) / segmentLength
                    let startInterval = points[index - 1].timestamp.timeIntervalSinceReferenceDate
                    let endInterval = points[index].timestamp.timeIntervalSinceReferenceDate
                    result = Date(timeIntervalSinceReferenceDate: startInterval + (endInterval - startInterval) * fraction)
                }
                break
            }
        }
        return result
    }

    /// Meilleure allure sur un kilomètre complet (« meilleur km »), en s/km.
    /// Les bornes de chaque kilomètre sont interpolées sur le tracé ; c'est une allure
    /// lissée sur 1 km, comparable à celle de l'app Fitness (pas un pic instantané).
    /// Renvoie nil si le tracé couvre moins d'un kilomètre.
    public static func best_kilometer_pace_sec_per_km(from points: [GPSSample]) -> Double? {
        var result: Double?
        if points.count >= 2, let firstPoint = points.first {
            var cumulative: [Double] = []
            var total = 0.0
            for (index, point) in points.enumerated() {
                if index > 0 {
                    let previous = points[index - 1]
                    total += RunningMath.haversine_meters(
                        from_lat: previous.latitude,
                        from_lon: previous.longitude,
                        to_lat: point.latitude,
                        to_lon: point.longitude
                    )
                }
                cumulative.append(total)
            }
            if total >= 1000.0 {
                let kilometerCount = Int(total / 1000.0)
                var boundaryTimestamps: [Date] = [firstPoint.timestamp]
                for kilometer in 1...kilometerCount {
                    if let boundary = midpoint_timestamp(points: points, cumulative: cumulative, target: Double(kilometer) * 1000.0) {
                        boundaryTimestamps.append(boundary)
                    }
                }
                if boundaryTimestamps.count == kilometerCount + 1 {
                    var bestPace: Double?
                    for index in 1..<boundaryTimestamps.count {
                        // Chaque intervalle borde exactement 1 km : la durée (s) est l'allure (s/km).
                        let seconds = boundaryTimestamps[index].timeIntervalSince(boundaryTimestamps[index - 1])
                        if seconds > 0 {
                            var isBetter = false
                            if bestPace == nil {
                                isBetter = true
                            } else if let currentBest = bestPace {
                                isBetter = seconds < currentBest
                            }
                            if isBetter {
                                bestPace = seconds
                            }
                        }
                    }
                    result = bestPace
                }
            }
        }
        return result
    }
}
