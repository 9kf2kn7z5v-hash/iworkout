import Foundation

/// Statistiques étendues sur l'ensemble des séances : records aux distances
/// standards (interpolés), fenêtres glissantes 7/28 jours, charge TRIMP et
/// ratio aigu/chronique.
/// Toutes les valeurs proviennent des données réelles ; une absence reste nil
/// (jamais inventée). Le ratio aigu/chronique est un indicateur d'interprétation,
/// jamais un diagnostic.
public struct FleetExtendedStats: Sendable {
    /// Meilleur temps par distance standard (minimum inter-séances, interpolé).
    public let bestStandardTimes: [SessionRecords.StandardTime]
    /// Allure du meilleur kilomètre (min des splits km complets de toutes les séances).
    public let bestKilometerPaceSecPerKm: Double?
    public let longestDistanceMeters: Double
    public let longestDistanceDate: Date?
    public let longestDurationSeconds: TimeInterval
    public let longestDurationDate: Date?
    /// Plus haute vitesse moyenne observée (km/h).
    public let maxAvgSpeedKmh: Double?
    // Fenêtre 7 jours (séances dont le début est dans la fenêtre).
    public let distance7DaysMeters: Double
    public let activeSeconds7Days: TimeInterval
    public let avgPace7DaysSecPerKm: Double?
    public let sessionCount7Days: Int
    // Fenêtre 28 jours.
    public let distance28DaysMeters: Double
    public let activeSeconds28Days: TimeInterval
    public let avgPace28DaysSecPerKm: Double?
    public let sessionCount28Days: Int
    /// Somme des TRIMP (estimation Banister) sur 7 / 28 jours (nil si aucune FC exploitable).
    public let trimp7Days: Double?
    public let trimp28Days: Double?
    /// Ratio aigu/chronique = (TRIMP7/7) / (TRIMP28/28). Indicateur, non diagnostique.
    public let acuteChronicRatio: Double?
    /// Nombre de semaines distinctes (sur les 8 dernières) avec au moins une séance.
    public let activeWeeksLast8Weeks: Int
    public let trace: MetricTrace

    public init(
        bestStandardTimes: [SessionRecords.StandardTime],
        bestKilometerPaceSecPerKm: Double?,
        longestDistanceMeters: Double,
        longestDistanceDate: Date?,
        longestDurationSeconds: TimeInterval,
        longestDurationDate: Date?,
        maxAvgSpeedKmh: Double?,
        distance7DaysMeters: Double,
        activeSeconds7Days: TimeInterval,
        avgPace7DaysSecPerKm: Double?,
        sessionCount7Days: Int,
        distance28DaysMeters: Double,
        activeSeconds28Days: TimeInterval,
        avgPace28DaysSecPerKm: Double?,
        sessionCount28Days: Int,
        trimp7Days: Double?,
        trimp28Days: Double?,
        acuteChronicRatio: Double?,
        activeWeeksLast8Weeks: Int,
        trace: MetricTrace
    ) {
        self.bestStandardTimes = bestStandardTimes
        self.bestKilometerPaceSecPerKm = bestKilometerPaceSecPerKm
        self.longestDistanceMeters = longestDistanceMeters
        self.longestDistanceDate = longestDistanceDate
        self.longestDurationSeconds = longestDurationSeconds
        self.longestDurationDate = longestDurationDate
        self.maxAvgSpeedKmh = maxAvgSpeedKmh
        self.distance7DaysMeters = distance7DaysMeters
        self.activeSeconds7Days = activeSeconds7Days
        self.avgPace7DaysSecPerKm = avgPace7DaysSecPerKm
        self.sessionCount7Days = sessionCount7Days
        self.distance28DaysMeters = distance28DaysMeters
        self.activeSeconds28Days = activeSeconds28Days
        self.avgPace28DaysSecPerKm = avgPace28DaysSecPerKm
        self.sessionCount28Days = sessionCount28Days
        self.trimp7Days = trimp7Days
        self.trimp28Days = trimp28Days
        self.acuteChronicRatio = acuteChronicRatio
        self.activeWeeksLast8Weeks = activeWeeksLast8Weeks
        self.trace = trace
    }
}

/// Calcul des statistiques étendues depuis les séances (logique pure, testable).
public enum FleetExtendedStatsCalculator {

    /// v2 : séries de distance effectives (dérivation GPS pour les séances pré-v2).
    public static let formulaVersion = 2

    /// Agrège toutes les séances ; les valeurs absentes restent nil.
    /// Les distances standards sont des temps interpolés (distance système ou tracé GPS, non homologués).
    public static func compute(sessions: [RunningSession], settings: AppSettings, now: Date) -> FleetExtendedStats {
        var bestTimesByDistance: [Double: SessionRecords.StandardTime] = [:]
        var bestKmPace: Double?
        var longestDistance = 0.0
        var longestDistanceDate: Date?
        var longestDuration: TimeInterval = 0
        var longestDurationDate: Date?
        var maxSpeed: Double?
        var distance7 = 0.0
        var active7: TimeInterval = 0
        var count7 = 0
        var distance28 = 0.0
        var active28: TimeInterval = 0
        var count28 = 0
        var trimp7Sum = 0.0
        var trimp7HasData = false
        var trimp28Sum = 0.0
        var trimp28HasData = false
        var weekKeys = Set<String>()

        let window7Start = now.addingTimeInterval(-7 * 86400)
        let window28Start = now.addingTimeInterval(-28 * 86400)
        let window8WeeksStart = now.addingTimeInterval(-8 * 7 * 86400)

        for session in sessions {
            // Série de distance effective : enregistrée, ou dérivée du tracé GPS
            // pour les séances antérieures au schéma v2.
            let distance = DistanceSeriesResolver.resolve(session)
            // Records aux distances standards (temps minimum par distance).
            let standardTimes = SessionRecords.standard_times(
                distanceSamples: distance.samples,
                totalDistanceMeters: session.distanceMeters
            )
            for time in standardTimes {
                if let current = bestTimesByDistance[time.distanceMeters] {
                    if time.seconds < current.seconds {
                        bestTimesByDistance[time.distanceMeters] = time
                    }
                } else {
                    bestTimesByDistance[time.distanceMeters] = time
                }
            }
            // Meilleur kilomètre complet.
            let kilometerSplits = SplitCalculator.compute_kilometer_splits(split_input(session, distanceSamples: distance.samples))
            for split in kilometerSplits {
                if split.kind == .kilometer {
                    if let pace = split.paceSecPerKm {
                        if pace > 0 {
                            var improves_best = false
                            if let current = bestKmPace {
                                if pace < current {
                                    improves_best = true
                                }
                            } else {
                                improves_best = true
                            }
                            if improves_best {
                                bestKmPace = pace
                            }
                        }
                    }
                }
            }
            // Records de distance / durée / vitesse moyenne.
            if session.distanceMeters > longestDistance {
                longestDistance = session.distanceMeters
                longestDistanceDate = session.startDate
            }
            if session.activeDuration > longestDuration {
                longestDuration = session.activeDuration
                longestDurationDate = session.startDate
            }
            if let speed = session.avgSpeedKmh {
                var improves_max = false
                if let current = maxSpeed {
                    if speed > current {
                        improves_max = true
                    }
                } else {
                    improves_max = true
                }
                if improves_max {
                    maxSpeed = speed
                }
            }
            // Fenêtres glissantes.
            if session.startDate >= window7Start {
                distance7 += session.distanceMeters
                active7 += session.activeDuration
                count7 += 1
                if let trimp = session_trimp(session, settings: settings) {
                    trimp7Sum += trimp
                    trimp7HasData = true
                }
            }
            if session.startDate >= window28Start {
                distance28 += session.distanceMeters
                active28 += session.activeDuration
                count28 += 1
                if let trimp = session_trimp(session, settings: settings) {
                    trimp28Sum += trimp
                    trimp28HasData = true
                }
            }
            // Régularité : semaines distinctes sur 8 semaines glissantes.
            if session.startDate >= window8WeeksStart {
                weekKeys.insert(week_key(session.startDate))
            }
        }

        var bestStandardTimes: [SessionRecords.StandardTime] = []
        for distance in SessionRecords.standardDistancesMeters {
            if let time = bestTimesByDistance[distance] {
                bestStandardTimes.append(time)
            }
        }
        var pace7: Double?
        if active7 > 0 {
            pace7 = RunningMath.pace_sec_per_km(active_seconds: active7, distance_meters: distance7)
        }
        var pace28: Double?
        if active28 > 0 {
            pace28 = RunningMath.pace_sec_per_km(active_seconds: active28, distance_meters: distance28)
        }
        var trimp7: Double?
        if trimp7HasData {
            trimp7 = trimp7Sum
        }
        var trimp28: Double?
        if trimp28HasData {
            trimp28 = trimp28Sum
        }
        var ratio: Double?
        if let trimp7, let trimp28 {
            let chronicPerDay = trimp28 / 28.0
            if chronicPerDay > 0 {
                ratio = (trimp7 / 7.0) / chronicPerDay
            }
        }
        let reliability: MetricReliability
        if sessions.count >= 4 {
            reliability = .high
        } else if sessions.count >= 1 {
            reliability = .medium
        } else {
            reliability = .low
        }
        let trace = MetricTrace(
            source: .calculated,
            reliability: reliability,
            sampleCount: sessions.count,
            coveredSeconds: nil,
            formulaVersion: Self.formulaVersion,
            limitations: "Temps standards interpolés sur la distance système ou le tracé GPS pour les séances antérieures au schéma v2 (non homologués). TRIMP = estimation Banister. Ratio aigu/chronique : indicateur, non diagnostique."
        )
        return FleetExtendedStats(
            bestStandardTimes: bestStandardTimes,
            bestKilometerPaceSecPerKm: bestKmPace,
            longestDistanceMeters: longestDistance,
            longestDistanceDate: longestDistanceDate,
            longestDurationSeconds: longestDuration,
            longestDurationDate: longestDurationDate,
            maxAvgSpeedKmh: maxSpeed,
            distance7DaysMeters: distance7,
            activeSeconds7Days: active7,
            avgPace7DaysSecPerKm: pace7,
            sessionCount7Days: count7,
            distance28DaysMeters: distance28,
            activeSeconds28Days: active28,
            avgPace28DaysSecPerKm: pace28,
            sessionCount28Days: count28,
            trimp7Days: trimp7,
            trimp28Days: trimp28,
            acuteChronicRatio: ratio,
            activeWeeksLast8Weeks: weekKeys.count,
            trace: trace
        )
    }

    /// Entrée du calculateur de splits pour une séance (série de distance effective).
    private static func split_input(_ session: RunningSession, distanceSamples: [MetricSample]) -> SplitCalculator.Input {
        SplitCalculator.Input(
            startDate: session.startDate,
            endDate: session.endDate,
            pauses: session.pauses,
            distanceSamples: distanceSamples,
            stepCountSamples: session.stepCountSamples,
            heartRateSamples: session.heartRateSamples,
            cadenceSamples: session.cadenceSamples,
            powerSamples: session.powerSamples,
            gpsPoints: session.gpsPoints,
            totalDistanceMeters: session.distanceMeters,
            activeDuration: session.activeDuration
        )
    }

    /// TRIMP de la séance (nil si FC insuffisante ou paramètres invalides).
    private static func session_trimp(_ session: RunningSession, settings: AppSettings) -> Double? {
        let input = TrimpCalculator.Input(
            heartRateSamples: session.heartRateSamples,
            zones: session.heartRateZones,
            restingHeartRateBpm: Double(settings.restingHeartRateBpm),
            maxHeartRateBpm: Double(settings.maxHeartRateBpm),
            gender: settings.trimpGender,
            activeDuration: session.activeDuration,
            distanceMeters: session.distanceMeters
        )
        let report = TrimpCalculator.compute(input)
        var result: Double?
        if let report {
            result = report.totalTrimp
        }
        return result
    }

    /// Clé de semaine ISO (année-semaine) pour compter les semaines actives.
    private static func week_key(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return "\(components.yearForWeekOfYear ?? 0)-\(components.weekOfYear ?? 0)"
    }
}
