import Foundation

/// Charge d'entraînement calculée jour par jour sur tout l'historique.
///
/// - Charge d'une séance : TRIMP de Banister, mesuré si la fréquence cardiaque couvre au
///   moins 80 % du temps actif. Sinon, estimé par la durée et l'intensité habituelle du même
///   sport (médiane de cinq séances au moins), et toujours signalé comme tel.
/// - Fond (42 jours) et fatigue (7 jours) : moyennes mobiles exponentielles de la charge
///   quotidienne, normalisées par le poids des jours connus. Forme du jour : fond de la
///   veille moins fatigue de la veille.
/// - Monotonie de Foster : moyenne quotidienne / écart type sur 7 jours. Contrainte :
///   charge des 7 jours × monotonie.
public struct TrainingLoad: Sendable {
    public struct SessionLoad: Sendable {
        public let value: Double
        public let isEstimated: Bool
    }

    public struct Day: Identifiable, Sendable {
        public let date: Date
        public internal(set) var load = 0.0
        public internal(set) var estimated = 0.0
        public internal(set) var sessions = 0
        public internal(set) var meters = 0.0
        public internal(set) var seconds = 0.0
        public internal(set) var fitness = 0.0
        public internal(set) var fatigue = 0.0
        /// Fond moins fatigue, à l'issue de la veille.
        public internal(set) var form = 0.0
        public var id: Date { date }
    }

    public struct Window: Identifiable, Sendable {
        public let days: Int
        public let sessions: Int
        public let meters: Double
        public let seconds: Double
        public let ascent: Double
        /// Nil si aucune séance n'a de charge exploitable.
        public let load: Double?
        public let estimated: Int
        public let missing: Int
        public var id: Int { days }
    }

    /// Temps et charge répartis autour des deux seuils.
    public struct Intensity: Sendable {
        /// Sous le premier seuil (moins de 89 % de la FC au seuil), entre les deux, au-dessus de 102 %.
        public let seconds: [Double]
        public let load: [Double]
        public let zoneSeconds: [Int: Double]
        public var totalSeconds: Double { seconds.reduce(0, +) }
    }

    static let fitnessDays = 42.0, fatigueDays = 7.0
    public static let warmupDays = 42

    /// Du premier jour connu à aujourd'hui, repos compris.
    public let days: [Day]
    public let loads: [UUID: SessionLoad]
    public let windows: [Window]
    /// Fatigue rapportée au fond. Nil tant que l'historique est trop court.
    public let ratio: Double?
    public let monotony: Double?
    public let strain: Double?
    public let intensity: Intensity

    public var today: Day? { days.last }
    /// Les moyennes sur 42 jours ne sont pas stabilisées avant cette date.
    public var reliableFrom: Date? { days.count > Self.warmupDays ? days[Self.warmupDays].date : nil }
    public var isWarm: Bool { days.count > Self.warmupDays }

    public func window(_ days: Int) -> Window? { windows.first { $0.days == days } }

    public init(_ digests: [SessionDigest], settings: AppSettings, thresholdHeart: Double? = nil, now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let history = digests.filter { $0.end <= now && $0.activeSeconds > 0 }.sorted { $0.start < $1.start }
        var loads: [UUID: SessionLoad] = [:]
        var rates: [String: [Double]] = [:]
        for item in history {
            if let value = item.trimp(settings), value.isFinite {
                loads[item.id] = SessionLoad(value: value, isEstimated: false)
                if item.activeSeconds >= 600 { rates[item.activity, default: []].append(value / item.activeSeconds) }
            }
        }
        for item in history where loads[item.id] == nil {
            if let values = rates[item.activity], values.count >= 5, let rate = RunningMath.median(values) {
                loads[item.id] = SessionLoad(value: rate * item.activeSeconds, isEstimated: true)
            }
        }
        self.loads = loads

        // Journées civiles : le passage à l'heure d'été ne décale ni ne double un jour.
        var days: [Day] = []
        if let first = history.first {
            var date = calendar.startOfDay(for: first.start)
            while date <= today {
                days.append(Day(date: date))
                guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
                date = calendar.startOfDay(for: next)
            }
            let positions = Dictionary(days.enumerated().map { ($1.date, $0) }, uniquingKeysWith: { a, _ in a })
            for item in history {
                guard let index = positions[calendar.startOfDay(for: item.start)] else { continue }
                let load = loads[item.id]
                days[index].load += load?.value ?? 0
                days[index].estimated += load?.isEstimated == true ? load?.value ?? 0 : 0
                days[index].sessions += 1
                days[index].meters += item.meters
                days[index].seconds += item.activeSeconds
            }
            let slow = 1 - exp(-1 / Self.fitnessDays), quick = 1 - exp(-1 / Self.fatigueDays)
            var fitness = 0.0, fatigue = 0.0
            for index in days.indices {
                days[index].form = index > 0 ? days[index - 1].fitness - days[index - 1].fatigue : 0
                fitness += (days[index].load - fitness) * slow
                fatigue += (days[index].load - fatigue) * quick
                // Moyennes pondérées des seuls jours connus : un historique récent n'est pas
                // comparé à un passé supposé sans entraînement.
                let count = Double(index + 1)
                days[index].fitness = fitness / (1 - exp(-count / Self.fitnessDays))
                days[index].fatigue = fatigue / (1 - exp(-count / Self.fatigueDays))
            }
        }
        self.days = days

        windows = [7, 28, 42, 90, 365].map { length in
            let start = calendar.date(byAdding: .day, value: 1 - length, to: today) ?? today
            let used = history.filter { $0.start >= start }
            let known = used.compactMap { loads[$0.id] }
            return Window(days: length, sessions: used.count, meters: used.reduce(0) { $0 + $1.meters },
                          seconds: used.reduce(0) { $0 + $1.activeSeconds }, ascent: used.reduce(0) { $0 + ($1.ascent ?? 0) },
                          load: known.isEmpty ? nil : known.reduce(0) { $0 + $1.value },
                          estimated: known.filter(\.isEstimated).count, missing: used.count - known.count)
        }

        if let last = days.last, days.count > Self.warmupDays, last.fitness > 1 {
            ratio = last.fatigue / last.fitness
        } else { ratio = nil }
        let week = days.suffix(7).map(\.load)
        let mean = week.reduce(0, +) / 7
        let deviation = week.count == 7 ? SessionRecords.standard_deviation(week) : 0
        // Sept jours identiques : l'indicateur n'est pas défini.
        monotony = mean > 0 && deviation > 0.01 * mean ? mean / deviation : nil
        strain = monotony.map { $0 * mean * 7 }

        let start = calendar.date(byAdding: .day, value: -27, to: today) ?? today
        intensity = Self.intensity(history.filter { $0.start >= start }, settings: settings, thresholdHeart: thresholdHeart)
    }

    public static func intensity(_ digests: [SessionDigest], settings: AppSettings, thresholdHeart: Double?) -> Intensity {
        let rest = Double(settings.restingHeartRateBpm), range = Double(settings.maxHeartRateBpm) - rest
        let threshold = thresholdHeart ?? rest + AerobicModel.sustainableFraction(minutes: 60) * range
        var seconds = [0.0, 0, 0], load = [0.0, 0, 0], zones: [Int: Double] = [:]
        for item in digests {
            for (bpm, time) in item.heartSeconds {
                let level = Double(bpm) / threshold
                let band = level < 0.89 ? 0 : level <= 1.02 ? 1 : 2
                seconds[band] += time
                if range >= TrimpCalculator.minHrRangeBpm {
                    load[band] += TrimpCalculator.banister_contribution(minutes: time / 60, hrr: max(0, (Double(bpm) - rest) / range), gender: settings.trimpGender)
                }
                zones[settings.heartRateZones.zone_index(for_bpm: Double(bpm)), default: 0] += time
            }
        }
        return Intensity(seconds: seconds, load: load, zoneSeconds: zones)
    }

    // MARK: - Charge d'une séance

    /// Charge d'une heure au seuil : sert d'unité commune (100 points).
    public static func thresholdHour(settings: AppSettings, thresholdHeart: Double) -> Double? {
        let rest = Double(settings.restingHeartRateBpm), range = Double(settings.maxHeartRateBpm) - rest
        guard range >= TrimpCalculator.minHrRangeBpm, thresholdHeart > rest else { return nil }
        let value = TrimpCalculator.banister_contribution(minutes: 60, hrr: (thresholdHeart - rest) / range, gender: settings.trimpGender)
        return value > 0 ? value : nil
    }

    /// Délai avant que la fatigue redescende au niveau du fond, sans nouvel entraînement.
    /// Il découle des deux décroissances exponentielles, pas d'une mesure de récupération.
    public var recoveryHours: Double? {
        guard isWarm, let day = days.last, day.fitness > 1 else { return nil }
        guard day.fatigue > day.fitness else { return 0 }
        let rate = 1 / Self.fatigueDays - 1 / Self.fitnessDays
        return min(120, log(day.fatigue / day.fitness) / rate * 24)
    }
}
