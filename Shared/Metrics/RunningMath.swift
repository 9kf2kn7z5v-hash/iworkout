import Foundation

public extension RunningMath {
    struct DistanceHalves: Sendable {
        public let firstSeconds: Double
        public let secondSeconds: Double
        public let halfDistanceM: Double
    }

    /// Temps actifs de chaque moitié, à partir du franchissement mesuré du milieu.
    static func distance_halves(session: RunningSession, samples: [MetricSample]) -> DistanceHalves? {
        let half = session.distanceMeters / 2
        guard half.isFinite, half > 0 else { return nil }
        let ordered = samples.filter {
            $0.value.isFinite && $0.value >= 0 && $0.timestamp >= session.startDate && $0.timestamp <= session.endDate
        }.sorted { $0.timestamp < $1.timestamp }
        guard ordered.count >= 2 else { return nil }
        for index in 1..<ordered.count {
            let a = ordered[index - 1], b = ordered[index]
            guard a.value <= half, b.value >= half, b.value > a.value, b.timestamp > a.timestamp else { continue }
            let fraction = (half - a.value) / (b.value - a.value)
            let crossing = a.timestamp.addingTimeInterval(b.timestamp.timeIntervalSince(a.timestamp) * fraction)
            let first = active_duration(start: session.startDate, end: crossing, pauses: session.pauses)
            let second = active_duration(start: crossing, end: session.endDate, pauses: session.pauses)
            guard first > 0, second > 0 else { return nil }
            return DistanceHalves(firstSeconds: first, secondSeconds: second, halfDistanceM: half)
        }
        return nil
    }
}

/// Distribution et meilleurs efforts continus calculés sur la puissance enregistrée.
public enum PowerProfile {
    public struct Bin: Identifiable, Sendable {
        public let watts: Double
        public let seconds: Double
        public var id: Double { watts }
    }
    public struct Effort: Identifiable, Sendable {
        public let seconds: Double
        public let watts: Double
        public var id: Double { seconds }
    }
    private struct Interval {
        let start: Date
        let end: Date
        let watts: Double
    }

    private static func intervals(_ samples: [MetricSample], start: Date, end: Date, pauses: [PauseInterval]) -> [Interval] {
        let sorted = samples.filter { $0.value.isFinite && $0.value >= 0 }.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count > 1, end > start else { return [] }
        var result: [Interval] = []
        for i in 0..<(sorted.count - 1) {
            let a = sorted[i], b = sorted[i + 1]
            let gap = b.timestamp.timeIntervalSince(a.timestamp)
            guard gap > 0, gap <= 30 else { continue }
            let lower = max(start, a.timestamp), upper = min(end, b.timestamp)
            guard upper > lower else { continue }
            for (lo, hi) in SplitCalculator.active_intervals(start: lower, end: upper, pauses: pauses) where hi > lo {
                result.append(Interval(start: lo, end: hi, watts: a.value))
            }
        }
        return result
    }

    public static func distribution(_ samples: [MetricSample], start: Date, end: Date, pauses: [PauseInterval]) -> [Bin] {
        var bins: [Double: Double] = [:]
        for interval in intervals(samples, start: start, end: end, pauses: pauses) {
            let bin = floor(interval.watts / 25) * 25
            bins[bin, default: 0] += interval.end.timeIntervalSince(interval.start)
        }
        return bins.keys.sorted().map { Bin(watts: $0, seconds: bins[$0] ?? 0) }
    }

    public static func best_efforts(_ samples: [MetricSample], start: Date, end: Date, pauses: [PauseInterval],
                                    durations: [Double]) -> [Effort] {
        var runs: [[Interval]] = []
        for interval in intervals(samples, start: start, end: end, pauses: pauses) {
            if let last = runs.last?.last, abs(last.end.timeIntervalSince(interval.start)) < 0.001 {
                runs[runs.count - 1].append(interval)
            } else {
                runs.append([interval])
            }
        }
        var best: [Double: Double] = [:]
        for run in runs {
            guard !run.isEmpty else { continue }
            var times = [0.0], energy = [0.0]
            for interval in run {
                let seconds = interval.end.timeIntervalSince(interval.start)
                times.append(times[times.count - 1] + seconds)
                energy.append(energy[energy.count - 1] + seconds * interval.watts)
            }
            func integral(_ t: Double) -> Double {
                var lo = 0, hi = times.count - 1
                while lo + 1 < hi {
                    let mid = (lo + hi) / 2
                    if times[mid] <= t { lo = mid } else { hi = mid }
                }
                return energy[lo] + (t - times[lo]) * run[lo].watts
            }
            for duration in durations where duration.isFinite && duration > 0 && duration <= (times.last ?? 0) {
                for boundary in times {
                    for start in [boundary, boundary - duration] where start >= 0 && start + duration <= (times.last ?? 0) {
                        let mean = (integral(start + duration) - integral(start)) / duration
                        best[duration] = max(best[duration] ?? 0, mean)
                    }
                }
            }
        }
        return best.keys.sorted().map { Effort(seconds: $0, watts: best[$0] ?? 0) }
    }
}

/// Fonctions mathématiques pures du domaine course à pied.
/// Toutes les formules sont documentées et unit-testées ; aucune dépendance système.
public enum RunningMath {

    /// Distance orthodromique entre deux positions (formule de Haversine), en mètres.
    public static func haversine_meters(
        from_lat fromLatitude: Double,
        from_lon fromLongitude: Double,
        to_lat toLatitude: Double,
        to_lon toLongitude: Double
    ) -> Double {
        let earthRadiusMeters = 6371000.0
        let latDelta = degrees_to_radians(toLatitude - fromLatitude)
        let lonDelta = degrees_to_radians(toLongitude - fromLongitude)
        let latFrom = degrees_to_radians(fromLatitude)
        let latTo = degrees_to_radians(toLatitude)
        let a = sin(latDelta / 2) * sin(latDelta / 2)
            + cos(latFrom) * cos(latTo) * sin(lonDelta / 2) * sin(lonDelta / 2)
        // Les arrondis près des antipodes peuvent pousser a légèrement hors de [0, 1].
        let clamped = min(1.0, max(0.0, a))
        let c = 2 * atan2(sqrt(clamped), sqrt(1 - clamped))
        return earthRadiusMeters * c
    }

    /// Allure en s/km = temps actif (s) / distance (km).
    /// Renvoie nil si la distance est nulle ou négative (division par zéro interdite).
    public static func pace_sec_per_km(active_seconds seconds: Double, distance_meters meters: Double) -> Double? {
        if !meters.isFinite || !seconds.isFinite || meters <= 0 || seconds <= 0 {
            return nil
        }
        let kilometers = meters / 1000.0
        if kilometers <= 0 {
            return nil
        }
        let pace = seconds / kilometers
        return pace.isFinite ? pace : nil
    }

    /// Vitesse en km/h = distance (km) / temps (h).
    /// Renvoie nil si le temps est nul ou négatif.
    public static func speed_kmh(distance_meters meters: Double, seconds: Double) -> Double? {
        if !seconds.isFinite || !meters.isFinite || seconds <= 0 || meters < 0 {
            return nil
        }
        let kilometers = meters / 1000.0
        let hours = seconds / 3600.0
        let speed = kilometers / hours
        return speed.isFinite ? speed : nil
    }

    /// Temps actif = durée totale − somme des pauses, borné à zéro.
    public static func active_duration(start: Date, end: Date, pauses: [PauseInterval]) -> TimeInterval {
        let total = max(0, end.timeIntervalSince(start))
        return max(0, total - paused_duration(start: start, end: end, pauses: pauses))
    }

    /// Union des pauses, rognées aux bornes de la séance (sans double comptage).
    public static func paused_duration(start: Date, end: Date, pauses: [PauseInterval]) -> TimeInterval {
        guard start < end else { return 0 }
        let sorted = pauses.sorted { $0.start < $1.start }
        var coveredUntil = start
        var paused: TimeInterval = 0
        for pause in sorted {
            let lower = max(start, pause.start, coveredUntil)
            let upper = min(end, pause.end)
            if upper > lower {
                paused += upper.timeIntervalSince(lower)
                coveredUntil = upper
            }
        }
        return paused
    }

    /// Moyenne pondérée par les secondes effectivement couvertes. Chaque valeur
    /// est tenue jusqu'au prochain point seulement si l'intervalle est fiable.
    /// Les pauses et les bornes de la fenêtre sont retranchées ; aucun
    /// échantillon isolé ni trou prolongé n'est extrapolé.
    public static func covered_statistics(samples: [MetricSample], start: Date, end: Date,
                                          pauses: [PauseInterval] = [], maxGapSeconds: TimeInterval = 30) -> (mean: Double?, coveredSeconds: TimeInterval) {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 2, end > start else { return (nil, 0) }
        var integral = 0.0
        var covered: TimeInterval = 0
        for index in 0..<(sorted.count - 1) {
            let current = sorted[index]
            let next = sorted[index + 1]
            let gap = next.timestamp.timeIntervalSince(current.timestamp)
            guard current.value.isFinite, current.value >= 0, gap > 0, gap <= maxGapSeconds else { continue }
            let lower = max(start, current.timestamp)
            let upper = min(end, next.timestamp)
            let seconds = active_duration(start: lower, end: upper, pauses: pauses)
            if seconds > 0 {
                integral += current.value * seconds
                covered += seconds
            }
        }
        let mean = covered > 0 ? integral / covered : 0
        return (covered > 0 && mean.isFinite ? mean : nil, covered)
    }

    /// Moyenne simple d'une liste de valeurs (nil si liste vide).
    public static func mean(_ values: [Double]) -> Double? {
        if values.isEmpty {
            return nil
        }
        var total = 0.0
        for value in values {
            total += value
        }
        return total / Double(values.count)
    }

    /// Médiane d'une liste de valeurs (nil si liste vide).
    public static func median(_ values: [Double]) -> Double? {
        if values.isEmpty {
            return nil
        }
        let sorted = values.sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        }
        let lowerIndex = count / 2 - 1
        let upperIndex = count / 2
        return (sorted[lowerIndex] + sorted[upperIndex]) / 2.0
    }

    private static func degrees_to_radians(_ degrees: Double) -> Double {
        degrees * .pi / 180.0
    }
}

/// Conversions de directions angulaires pour la boussole et le vent.
public enum WindMath {

    /// Ramène un angle en degrés dans l'intervalle [0, 360).
    public static func normalized_degrees(_ degrees: Double) -> Double {
        var result = degrees.truncatingRemainder(dividingBy: 360.0)
        if result < 0 {
            result += 360.0
        }
        return result
    }

    /// Direction de DÉPLACEMENT du vent (sens où il souffle) à partir de la
    /// direction de PROVENANCE fournie par WeatherKit : provenance + 180°.
    public static func travel_direction(from_degrees: Double) -> Double {
        normalized_degrees(from_degrees + 180.0)
    }

    /// Vitesse en km/h depuis m/s.
    public static func kmh(from_ms metersPerSecond: Double) -> Double {
        metersPerSecond * 3.6
    }

    /// Point de la rose des vents (16 points) pour un angle horaire en degrés.
    public static func cardinal_name(_ degrees: Double) -> String {
        let names = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", tr("SSO"), tr("SO"), tr("OSO"), tr("O"), tr("ONO"), tr("NO"), tr("NNO")]
        guard degrees.isFinite else { return "--" }
        let index = Int((normalized_degrees(degrees) / 22.5).rounded()) % 16
        return names[index]
    }
}
