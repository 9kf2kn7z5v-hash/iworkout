import Foundation

/// Performance d'une séance : temps sur distances standards, meilleur/pire kilomètre,
/// variabilité et régularité de l'allure.
public enum SessionRecords {

    public static let formulaVersion = 3

    public static let standardDistancesMeters: [Double] = [
        100, 200, 400, 800, 1_000, 1_609.344, 2_000, 3_000, 5_000, 10_000,
        15_000, 20_000, 21_097.5, 25_000, 30_000, 35_000, 40_000, 42_195, 50_000, 100_000
    ]
    public static let standardDurationsSeconds: [TimeInterval] = [300, 600, 1_200, 1_800, 2_700, 3_600, 5_400, 7_200]

    public static func distanceLabel(_ meters: Double) -> String {
        switch meters {
        case 1_609.344: return "1 mile"
        case 21_097.5: return tr("Semi-marathon")
        case 42_195: return tr("Marathon")
        default:
            if meters < 1_000 { return "\(Formatters.number_string(meters, decimals: 0)) m" }
            return "\(Formatters.number_string(meters / 1000, decimals: 0)) km"
        }
    }

    /// Meilleur temps écoulé sur une distance standard, interpolé sur la série cumulée.
    /// Approximation : la distance GPS/système n'est pas une mesure de piste homologuée.
    public struct StandardTime: Codable, Hashable, Sendable {
        public let distanceMeters: Double
        public let seconds: TimeInterval
        /// true si le temps est issu d'une interpolation (distance non mesurée au mètre près).
        public let isInterpolated: Bool

        public init(distanceMeters: Double, seconds: TimeInterval, isInterpolated: Bool) {
            self.distanceMeters = distanceMeters
            self.seconds = seconds
            self.isInterpolated = isInterpolated
        }
    }

    /// Rapport de performance d'une séance.
    public struct Report: Codable, Hashable, Sendable {
        public let standardTimes: [StandardTime]
        /// Allure du meilleur kilomètre (s/km), nil si moins de 2 km couverts.
        public let bestKilometerPaceSecPerKm: Double?
        public let slowestKilometerPaceSecPerKm: Double?
        /// Écart meilleur/pire kilomètre en s/km.
        public let kilometerGapSecPerKm: Double?
        /// Variabilité de l'allure : écart-type / moyenne des allures kilométriques, en %.
        public let paceVariabilityPercent: Double?
        /// Régularité : 100 − variabilité, bornée à [0, 100] (nil si < 2 km).
        public let consistencyScore: Double?
        public let trace: MetricTrace

        public init(
            standardTimes: [StandardTime],
            bestKilometerPaceSecPerKm: Double?,
            slowestKilometerPaceSecPerKm: Double?,
            kilometerGapSecPerKm: Double?,
            paceVariabilityPercent: Double?,
            consistencyScore: Double?,
            trace: MetricTrace
        ) {
            self.standardTimes = standardTimes
            self.bestKilometerPaceSecPerKm = bestKilometerPaceSecPerKm
            self.slowestKilometerPaceSecPerKm = slowestKilometerPaceSecPerKm
            self.kilometerGapSecPerKm = kilometerGapSecPerKm
            self.paceVariabilityPercent = paceVariabilityPercent
            self.consistencyScore = consistencyScore
            self.trace = trace
        }
    }

    /// Calcule le rapport ; les champs sans données restent nil.
    public static func compute(kilometerSplits: [SessionSplit], distanceSamples: [MetricSample], totalDistanceMeters: Double,
                               wholeActivitySeconds: TimeInterval? = nil) -> Report {
        let standardTimes = standard_times(distanceSamples: distanceSamples, totalDistanceMeters: totalDistanceMeters,
                                           wholeActivitySeconds: wholeActivitySeconds)
        // Meilleur / pire kilomètre : seuls les km complets comptent (pas la fraction finale).
        let fullKilometers = kilometerSplits.filter { $0.kind == .kilometer }
        var paces: [Double] = []
        for split in fullKilometers {
            if let pace = split.paceSecPerKm, pace.isFinite, pace > 0 {
                paces.append(pace)
            }
        }
        let best = paces.min()
        let slowest = paces.max()
        var gap: Double?
        if let best, let slowest {
            gap = slowest - best
        }
        var variability: Double?
        var consistency: Double?
        if paces.count >= 2, let mean = RunningMath.mean(paces), mean > 0 {
            let stdDev = standard_deviation(paces)
            let cv = stdDev / mean * 100.0
            variability = cv
            consistency = min(100, max(0, 100 - cv))
        }
        let reliability: MetricReliability
        if paces.count >= 3 {
            reliability = .high
        } else if paces.count >= 2 {
            reliability = .medium
        } else {
            reliability = .low
        }
        let trace = MetricTrace(
            source: .calculated,
            reliability: reliability,
            sampleCount: paces.count,
            coveredSeconds: nil,
            formulaVersion: Self.formulaVersion,
            limitations: "Temps interpolés sur la distance système ; non homologués."
        )
        return Report(
            standardTimes: standardTimes,
            bestKilometerPaceSecPerKm: best,
            slowestKilometerPaceSecPerKm: slowest,
            kilometerGapSecPerKm: gap,
            paceVariabilityPercent: variability,
            consistencyScore: consistency,
            trace: trace
        )
    }

    /// Meilleurs temps écoulés sur une fenêtre contiguë de distance standard.
    /// `totalDistanceMeters` doit être plafonné à la distance totale HealthKit :
    /// une distance standard n'est jamais rapportée au-delà de la distance réelle.
    public static func standard_times(
        distanceSamples: [MetricSample],
        totalDistanceMeters: Double,
        wholeActivitySeconds: TimeInterval? = nil
    ) -> [StandardTime] {
        let series = normalized_distance_series(distanceSamples)
        return standardDistancesMeters.compactMap { target in
            guard let interval = recordWindow(series, meters: target, total: totalDistanceMeters,
                                              elapsed: wholeActivitySeconds) else { return nil }
            return StandardTime(distanceMeters: target, seconds: interval.seconds, isInterpolated: true)
        }
    }

    /// Une série incomplète peut contenir un record. En l’absence de franchissement
    /// mesuré, une activité tout juste plus longue donne une borne haute du temps.
    /// Une distance inférieure, même de quelques mètres, ne qualifie jamais.
    static func recordWindow(_ series: [MetricSample], meters: Double, total: Double,
                             elapsed: TimeInterval?) -> Window? {
        guard total.isFinite, total >= meters else { return nil }
        if series.count >= 3, let first = series.first, let last = series.last,
           last.value - first.value <= total * 1.05,
           let result = bestWindow(series, span: meters, fixedTime: false),
           meters / result.seconds <= 13, result.seconds <= (elapsed ?? .infinity) + 0.001 {
            return result
        }
        guard let elapsed, elapsed.isFinite, elapsed > 0, total - meters <= meters * 0.002 else { return nil }
        return Window(start: nil, seconds: elapsed, meters: meters)
    }

    // MARK: - Helpers

    /// Nettoie les horodatages et les valeurs, mais conserve les plateaux :
    /// une immobilisation au milieu d'un effort doit compter dans son temps.
    static func normalized_distance_series(_ samples: [MetricSample]) -> [MetricSample] {
        let sorted = samples.filter {
            $0.value.isFinite && $0.value >= 0 && $0.timestamp.timeIntervalSinceReferenceDate.isFinite
        }.sorted {
            if $0.timestamp == $1.timestamp { return $0.value > $1.value }
            return $0.timestamp < $1.timestamp
        }
        var result: [MetricSample] = []
        for sample in sorted {
            if let last = result.last {
                if sample.timestamp <= last.timestamp || sample.value < last.value { continue }
            }
            result.append(sample)
        }
        return result
    }

    /// Interpolation de l'instant de franchissement d'une distance cumulée.
    /// En cas de plateau, le premier passage termine une performance, le
    /// dernier passage peut en commencer une. Recherche dichotomique O(log n).
    private static func crossing(_ series: [MetricSample], at target: Double, latest: Bool) -> Date? {
        guard let first = series.first, let last = series.last,
              target.isFinite, target >= first.value, target <= last.value else { return nil }
        var lower = 0
        var upper = series.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if series[middle].value < target || (latest && series[middle].value == target) {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        if latest, lower > 0, series[lower - 1].value == target {
            return series[lower - 1].timestamp
        }
        if lower < series.count, series[lower].value == target {
            return series[lower].timestamp
        }
        guard lower > 0, lower < series.count else { return nil }
        let left = series[lower - 1]
        let right = series[lower]
        let fraction = (target - left.value) / (right.value - left.value)
        return left.timestamp.addingTimeInterval(right.timestamp.timeIntervalSince(left.timestamp) * fraction)
    }

    /// Temps depuis le premier échantillon jusqu'au premier franchissement.
    public static func seconds_to_reach(_ samples: [MetricSample], targetMeters: Double) -> TimeInterval? {
        let series = normalized_distance_series(samples)
        guard let first = series.first,
              targetMeters > first.value,
              let finish = crossing(series, at: targetMeters, latest: false) else { return nil }
        let seconds = finish.timeIntervalSince(first.timestamp)
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    /// Record sur tout tronçon continu de distance donnée, temps horloge
    /// (pauses incluses à l'intérieur du tronçon), non homologué.
    public static func fastest_time(distanceSamples: [MetricSample], distanceMeters: Double) -> TimeInterval? {
        bestWindow(normalized_distance_series(distanceSamples), span: distanceMeters, fixedTime: false)?.seconds
    }

    struct Window {
        let start: Date?
        let seconds: TimeInterval
        let meters: Double
    }

    /// Les deux extrema d'une différence de fonctions affines par morceaux se
    /// cherchent aux ruptures de l'une OU de l'autre. Deux balayages monotones
    /// parcourent ces candidats en O(n) par objectif. Pour les plateaux, tester
    /// chaque départ et retenir la première arrivée (inverse pour l'autre sens).
    static func bestWindow(_ series: [MetricSample], span: Double, fixedTime: Bool) -> Window? {
        guard let first = series.first, let last = series.last, span.isFinite, span > 0 else { return nil }
        func x(_ point: MetricSample) -> Double {
            fixedTime ? point.timestamp.timeIntervalSince(first.timestamp) : point.value
        }
        func y(_ point: MetricSample) -> Double {
            fixedTime ? point.value : point.timestamp.timeIntervalSince(first.timestamp)
        }
        guard x(last) - x(first) >= span else { return nil }
        var best: Window?
        func evaluate(_ index: Int, _ left: Int, _ right: Int, target: Double, forward: Bool) {
            let a = series[left], b = series[right]
            let delta = x(b) - x(a)
            let other = delta > 0 ? y(a) + (y(b) - y(a)) * ((target - x(a)) / delta) : y(a)
            let difference = forward ? other - y(series[index]) : y(series[index]) - other
            guard difference.isFinite, difference > 0 else { return }
            if fixedTime ? difference <= (best?.meters ?? 0) : difference >= (best?.seconds ?? .infinity) { return }
            let start = forward ? series[index].timestamp : first.timestamp.addingTimeInterval(fixedTime ? target : other)
            best = Window(start: start, seconds: fixedTime ? span : difference, meters: fixedTime ? difference : span)
        }
        var finish = 1
        for index in series.indices {
            let target = x(series[index]) + span
            if target > x(last) { break }
            while finish < series.count - 1 && x(series[finish]) < target { finish += 1 }
            evaluate(index, finish - 1, finish, target: target, forward: true)
        }
        var start = 0
        for index in series.indices {
            let target = x(series[index]) - span
            if target < x(first) { continue }
            while start < index - 1 && x(series[start + 1]) <= target { start += 1 }
            evaluate(index, start, start + 1, target: target, forward: false)
        }
        return best
    }

    /// Écart-type population d'une liste (0 si liste vide).
    public static func standard_deviation(_ values: [Double]) -> Double {
        var result = 0.0
        if values.count >= 2, let mean = RunningMath.mean(values) {
            var sum = 0.0
            for value in values {
                let delta = value - mean
                sum += delta * delta
            }
            result = sqrt(sum / Double(values.count))
        }
        return result
    }
}

/// Records et charges glissantes sur l'ensemble des séances.
public enum FleetRecords {

    public static let formulaVersion = 3

    /// Record sur une distance standard (interpolée), avec la séance qui l'a établi.
    public struct DistanceRecord: Codable, Hashable, Sendable {
        public let distanceMeters: Double
        public let bestSeconds: TimeInterval
        public let sessionID: UUID
        public let sessionDate: Date
        /// Toujours true ici : la distance est interpolée, jamais mesurée officiellement.
        public let isApproximate: Bool

        public init(distanceMeters: Double, bestSeconds: TimeInterval, sessionID: UUID, sessionDate: Date, isApproximate: Bool) {
            self.distanceMeters = distanceMeters
            self.bestSeconds = bestSeconds
            self.sessionID = sessionID
            self.sessionDate = sessionDate
            self.isApproximate = isApproximate
        }
    }

    /// Fenêtre de charge aiguë/chronique (7 ou 28 jours).
    /// Formule : somme des TRIMP des séances dont la date tombe dans la fenêtre glissante.
    /// Limitations documentées : c'est un indicateur de volume de charge, PAS un diagnostic
    /// de risque de blessure ; le ratio aigu/chronique ne doit pas être interprété comme tel.
    public struct LoadWindow: Codable, Hashable, Sendable {
        public let windowDays: Int
        public let endDate: Date
        public let totalTrimp: Double
        public let totalDistanceMeters: Double
        public let totalActiveSeconds: TimeInterval
        public let sessionCount: Int
        /// Allure moyenne de la fenêtre (s/km), nil si distance nulle.
        public let avgPaceSecPerKm: Double?

        public init(
            windowDays: Int,
            endDate: Date,
            totalTrimp: Double,
            totalDistanceMeters: Double,
            totalActiveSeconds: TimeInterval,
            sessionCount: Int,
            avgPaceSecPerKm: Double?
        ) {
            self.windowDays = windowDays
            self.endDate = endDate
            self.totalTrimp = totalTrimp
            self.totalDistanceMeters = totalDistanceMeters
            self.totalActiveSeconds = totalActiveSeconds
            self.sessionCount = sessionCount
            self.avgPaceSecPerKm = avgPaceSecPerKm
        }
    }

    /// Rapport de records.
    public struct Report: Codable, Hashable, Sendable {
        public let distanceRecords: [DistanceRecord]
        /// Meilleur kilomètre (allure s/km) sur toutes les séances.
        public let bestKilometerPaceSecPerKm: Double?
        public let bestKilometerSessionID: UUID?
        public let longestDistanceMeters: Double
        public let longestDurationSeconds: TimeInterval
        public let highestAvgSpeedKmh: Double?
        public let load7Days: LoadWindow
        public let load28Days: LoadWindow

        public init(
            distanceRecords: [DistanceRecord],
            bestKilometerPaceSecPerKm: Double?,
            bestKilometerSessionID: UUID?,
            longestDistanceMeters: Double,
            longestDurationSeconds: TimeInterval,
            highestAvgSpeedKmh: Double?,
            load7Days: LoadWindow,
            load28Days: LoadWindow
        ) {
            self.distanceRecords = distanceRecords
            self.bestKilometerPaceSecPerKm = bestKilometerPaceSecPerKm
            self.bestKilometerSessionID = bestKilometerSessionID
            self.longestDistanceMeters = longestDistanceMeters
            self.longestDurationSeconds = longestDurationSeconds
            self.highestAvgSpeedKmh = highestAvgSpeedKmh
            self.load7Days = load7Days
            self.load28Days = load28Days
        }
    }

    /// Calcule les records et les fenêtres de charge.
    /// - Parameter trimpBySessionID : TRIMP connu par séance (vide si aucune analyse).
    public static func compute(
        sessions: [RunningSession],
        trimpBySessionID: [UUID: Double],
        performanceBySessionID: [UUID: SessionRecords.Report],
        endDate: Date
    ) -> Report {
        var seen = Set<UUID>()
        let eligible = sessions.filter { $0.startDate <= endDate && seen.insert($0.id).inserted }
        // Chaque séance est analysée une seule fois (et non une fois par distance).
        var bestByDistance: [Double: DistanceRecord] = [:]
        for session in eligible {
            let series = DistanceSeriesResolver.resolve(session).samples
            for time in SessionRecords.standard_times(distanceSamples: series, totalDistanceMeters: session.distanceMeters,
                                               wholeActivitySeconds: session.endDate.timeIntervalSince(session.startDate)) {
                if let current = bestByDistance[time.distanceMeters], current.bestSeconds <= time.seconds { continue }
                bestByDistance[time.distanceMeters] = DistanceRecord(
                    distanceMeters: time.distanceMeters, bestSeconds: time.seconds,
                    sessionID: session.id, sessionDate: session.startDate, isApproximate: true
                )
            }
        }
        let records = SessionRecords.standardDistancesMeters.compactMap { bestByDistance[$0] }
        // Meilleur kilomètre.
        var bestKmPace: Double?
        var bestKmID: UUID?
        for session in eligible {
            if let report = performanceBySessionID[session.id], let pace = report.bestKilometerPaceSecPerKm {
                if let currentBest = bestKmPace {
                    if pace < currentBest {
                        bestKmPace = pace
                        bestKmID = session.id
                    }
                } else {
                    bestKmPace = pace
                    bestKmID = session.id
                }
            }
        }
        // Plus grande distance / durée / vitesse moyenne.
        var longestDistance = 0.0
        var longestDuration: TimeInterval = 0
        var highestSpeed: Double?
        for session in eligible {
            if session.distanceMeters > longestDistance {
                longestDistance = session.distanceMeters
            }
            if session.activeDuration > longestDuration {
                longestDuration = session.activeDuration
            }
            if let speed = session.avgSpeedKmh {
                if let currentMax = highestSpeed {
                    if speed > currentMax {
                        highestSpeed = speed
                    }
                } else {
                    highestSpeed = speed
                }
            }
        }
        let load7 = rolling_load(sessions: eligible, trimpBySessionID: trimpBySessionID, windowDays: 7, endDate: endDate)
        let load28 = rolling_load(sessions: eligible, trimpBySessionID: trimpBySessionID, windowDays: 28, endDate: endDate)
        return Report(
            distanceRecords: records,
            bestKilometerPaceSecPerKm: bestKmPace,
            bestKilometerSessionID: bestKmID,
            longestDistanceMeters: longestDistance,
            longestDurationSeconds: longestDuration,
            highestAvgSpeedKmh: highestSpeed,
            load7Days: load7,
            load28Days: load28
        )
    }

    /// Charge glissante sur `windowDays` jours se terminant à `endDate`.
    public static func rolling_load(
        sessions: [RunningSession],
        trimpBySessionID: [UUID: Double],
        windowDays: Int,
        endDate: Date
    ) -> LoadWindow {
        let start = endDate.addingTimeInterval(-Double(windowDays) * 86400)
        var totalTrimp = 0.0
        var totalDistance = 0.0
        var totalActive: TimeInterval = 0
        var count = 0
        for session in sessions {
            if session.startDate >= start && session.startDate <= endDate {
                count += 1
                totalDistance += session.distanceMeters
                totalActive += session.activeDuration
                if let trimp = trimpBySessionID[session.id], trimp.isFinite, trimp >= 0 {
                    totalTrimp += trimp
                }
            }
        }
        let pace = RunningMath.pace_sec_per_km(active_seconds: totalActive, distance_meters: totalDistance)
        return LoadWindow(
            windowDays: windowDays,
            endDate: endDate,
            totalTrimp: totalTrimp,
            totalDistanceMeters: totalDistance,
            totalActiveSeconds: totalActive,
            sessionCount: count,
            avgPaceSecPerKm: pace
        )
    }
}
