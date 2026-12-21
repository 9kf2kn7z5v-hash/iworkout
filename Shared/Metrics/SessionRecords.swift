import Foundation

/// Performance d'une séance : temps sur distances standards, meilleur/pire kilomètre,
/// variabilité et régularité de l'allure.
public enum SessionRecords {

    public static let formulaVersion = 1

    /// Distances standards pour lesquelles un temps est calculé par interpolation
    /// (IW-UI-01-C04 §11 : ajout du mile et du 3 km ; jamais au-delà de la
    /// distance totale réelle de la séance — plafonné par l'appelant).
    public static let standardDistancesMeters: [Double] = [400, 800, 1000, 1609.344, 3000, 5000, 10000, 21097.5]

    /// Temps atteint une distance standard, interpolé sur la série de distance cumulée.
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
    public static func compute(kilometerSplits: [SessionSplit], distanceSamples: [MetricSample], totalDistanceMeters: Double) -> Report {
        let standardTimes = standard_times(distanceSamples: distanceSamples, totalDistanceMeters: totalDistanceMeters)
        // Meilleur / pire kilomètre : seuls les km complets comptent (pas la fraction finale).
        let fullKilometers = kilometerSplits.filter { $0.kind == .kilometer }
        var paces: [Double] = []
        for split in fullKilometers {
            if let pace = split.paceSecPerKm, pace > 0 {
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

    /// Temps atteints aux distances standards (uniquement celles couvertes par la séance).
    /// `totalDistanceMeters` doit être plafonné à la distance totale HealthKit :
    /// une distance standard n'est jamais rapportée au-delà de la distance réelle.
    public static func standard_times(distanceSamples: [MetricSample], totalDistanceMeters: Double) -> [StandardTime] {
        var result: [StandardTime] = []
        let series = sanitize(distanceSamples)
        if series.count >= 2 {
            for distance in standardDistancesMeters {
                if distance <= totalDistanceMeters {
                    if let seconds = seconds_to_reach(series, targetMeters: distance) {
                        let time = StandardTime(distanceMeters: distance, seconds: seconds, isInterpolated: true)
                        result.append(time)
                    }
                }
            }
        }
        return result
    }

    // MARK: - Helpers

    private static func sanitize(_ samples: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in samples {
            if let last = result.last {
                if sample.value > last.value {
                    result.append(sample)
                } else if sample.value == last.value && sample.timestamp > last.timestamp {
                    result[result.count - 1] = MetricSample(timestamp: sample.timestamp, value: sample.value)
                }
            } else {
                result.append(sample)
            }
        }
        return result
    }

    /// Secondes écoulées depuis le départ pour atteindre `targetMeters` (interpolation linéaire).
    public static func seconds_to_reach(_ series: [MetricSample], targetMeters: Double) -> TimeInterval? {
        var result: TimeInterval?
        let count = series.count
        if count >= 2 {
            var i = 0
            while i + 1 < count {
                let lower = series[i]
                let upper = series[i + 1]
                if lower.value < targetMeters && upper.value >= targetMeters {
                    let span = upper.value - lower.value
                    if span > 0 {
                        let fraction = (targetMeters - lower.value) / span
                        let interval = upper.timestamp.timeIntervalSince(lower.timestamp)
                        result = lower.timestamp.timeIntervalSince(series.first!.timestamp) + interval * fraction
                    }
                    break
                }
                i += 1
            }
        }
        return result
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

    public static let formulaVersion = 1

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
        // Records par distance standard (temps interpolés sur la série de distance).
        var records: [DistanceRecord] = []
        for distance in SessionRecords.standardDistancesMeters {
            var best: (seconds: TimeInterval, id: UUID, date: Date)?
            for session in sessions {
                if session.distanceMeters >= distance {
                    let times = SessionRecords.standard_times(
                        distanceSamples: session.distanceSamples,
                        totalDistanceMeters: session.distanceMeters
                    )
                    for standardTime in times where standardTime.distanceMeters == distance {
                        if let currentBest = best {
                            if standardTime.seconds < currentBest.seconds {
                                best = (standardTime.seconds, session.id, session.startDate)
                            }
                        } else {
                            best = (standardTime.seconds, session.id, session.startDate)
                        }
                    }
                }
            }
            if let best {
                let record = DistanceRecord(
                    distanceMeters: distance,
                    bestSeconds: best.seconds,
                    sessionID: best.id,
                    sessionDate: best.date,
                    isApproximate: true
                )
                records.append(record)
            }
        }
        // Meilleur kilomètre.
        var bestKmPace: Double?
        var bestKmID: UUID?
        for session in sessions {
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
        for session in sessions {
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
        let load7 = rolling_load(sessions: sessions, trimpBySessionID: trimpBySessionID, windowDays: 7, endDate: endDate)
        let load28 = rolling_load(sessions: sessions, trimpBySessionID: trimpBySessionID, windowDays: 28, endDate: endDate)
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
                if let trimp = trimpBySessionID[session.id] {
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
