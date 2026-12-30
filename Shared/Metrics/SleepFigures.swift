import Foundation

/// FC d'une nuit entière.
public struct SleepHeart: Equatable, Sendable {
    public let low: Double, mean: Double, high: Double
    public init(low: Double, mean: Double, high: Double) { self.low = low; self.mean = mean; self.high = high }
}

/// Respiration pendant le sommeil, telle qu'Apple la mesure et la classe.
public struct SleepBreathing: Equatable, Sendable {
    public let disturbances: Double?
    public let isElevated: Bool?
    /// Signalements d'apnée du sommeil sur 30 jours.
    public let alerts: Int
    public init(disturbances: Double?, isElevated: Bool?, alerts: Int) {
        self.disturbances = disturbances
        self.isElevated = isElevated
        self.alerts = alerts
    }
}

/// Minimum, moyenne et maximum d'une série, avec l'heure des extrêmes.
public struct SleepRange: Equatable, Sendable {
    public let low: MetricSample
    public let high: MetricSample
    public let mean: Double
    public let count: Int

    public init?(_ samples: [MetricSample]) {
        let usable = samples.filter { $0.value.isFinite && $0.value > 0 }
        guard let low = usable.min(by: { $0.value < $1.value }), let high = usable.max(by: { $0.value < $1.value }) else { return nil }
        self.low = low
        self.high = high
        count = usable.count
        mean = usable.reduce(0) { $0 + $1.value } / Double(usable.count)
    }
}

/// Horaires, phases et continuité d'une nuit.
///
/// - Le coucher et le lever viennent du temps « au lit » de Santé quand il touche la nuit et commence
///   moins de 4 h avant elle ; à défaut, du début et de la fin de l'enregistrement.
/// - Le délai d'endormissement n'existe que si un temps éveillé ou « au lit » précède le sommeil.
/// - Les réveils sont comptés entre l'endormissement et le réveil définitif. Un trou entre deux sommeils
///   séparés de moins de deux heures en est un, même si l'on s'est levé.
/// - Cycles : estimation, nombre de périodes de sommeil paradoxal séparées d'au moins 30 minutes.
public struct SleepFigures: Equatable, Sendable {
    public struct Stage: Equatable, Sendable, Identifiable {
        public let stage: SleepNight.Stage
        public let seconds: TimeInterval
        /// Part du sommeil ; nil pour l'éveil, qui n'en fait pas partie.
        public let share: Double?
        public let count: Int
        public let longest: TimeInterval
        /// FC moyenne pendant la phase.
        public let heart: Double?
        public var id: Int { stage.rawValue }
    }

    public let bedtime: Date
    public let rise: Date
    /// Vrai si Santé donne un temps « au lit ».
    public let hasBedRecord: Bool
    public let fellAsleep: Date
    public let wokeUp: Date
    public let asleep: TimeInterval
    public let latency: TimeInterval?
    public let stages: [Stage]
    public let wakes: [DateInterval]
    /// Levers entre deux sommeils de la nuit : hors du temps au lit.
    public let breaks: [DateInterval]
    public let longestStretch: TimeInterval
    /// Délai entre l'endormissement et la première phase concernée.
    public let firstDeep: TimeInterval?
    public let firstREM: TimeInterval?
    public let cycles: Int?

    public var inBed: TimeInterval { rise.timeIntervalSince(bedtime) - breaks.reduce(0) { $0 + $1.duration } }
    public var efficiency: Double { inBed > 0 ? min(1, asleep / inBed) : 0 }
    public var middle: Date { fellAsleep.addingTimeInterval(wokeUp.timeIntervalSince(fellAsleep) / 2) }
    public var awakeAfterSleep: TimeInterval { wakes.reduce(0) { $0 + $1.duration } }

    /// `segments` : lecture brute de Santé, temps « au lit » compris.
    public init?(night: SleepRecoveryMath.Episode, segments: [SleepRecoveryMath.SleepSegment], heart: [MetricSample] = []) {
        let parts = SleepRecoveryMath.bridged(SleepRecoveryMath.segments_in_episode(segments, episode: night))
        let sleeping = SleepRecoveryMath.asleepStages
        /// Intervalles des stades voulus, réunis quand ils se suivent.
        func runs(_ names: [String]) -> [DateInterval] {
            var result: [DateInterval] = []
            for part in parts where names.contains(part.stageName) {
                if let last = result.last, part.start.timeIntervalSince(last.end) < 1 {
                    result[result.count - 1] = DateInterval(start: last.start, end: part.end)
                } else { result.append(DateInterval(start: part.start, end: part.end)) }
            }
            return result
        }
        let sleep = runs(sleeping)
        guard let first = sleep.first?.start, let last = sleep.last?.end else { return nil }
        let bed = segments.filter {
            $0.stageName == "au lit" && $0.end > $0.start && $0.end >= night.start && $0.start <= night.end && night.start.timeIntervalSince($0.start) < 4 * 3_600
        }
        hasBedRecord = !bed.isEmpty
        let start = min(night.start, bed.map(\.start).min() ?? night.start)
        bedtime = start
        // Un temps « au lit » resté ouvert bien après le réveil n'est pas un lever.
        rise = max(night.end, bed.map(\.end).filter { $0.timeIntervalSince(night.end) < 4 * 3_600 }.max() ?? night.end)
        breaks = night.breaks ?? []
        fellAsleep = first
        wokeUp = last
        asleep = night.totalSleepSeconds
        latency = first > start ? first.timeIntervalSince(start) : nil
        longestStretch = sleep.map(\.duration).max() ?? 0
        wakes = runs(["éveillé"]).filter { $0.start >= first && $0.end <= last }

        let total = night.totalSleepSeconds
        stages = [(SleepNight.Stage.awake, "éveillé"), (.rem, "paradoxal"), (.core, "essentiel"), (.deep, "profond"), (.asleep, "non spécifié")].compactMap { stage, name in
            let spans = runs([name]), seconds = spans.reduce(0) { $0 + $1.duration }
            // Quelques secondes de désaccord entre deux mesures ne font pas une phase.
            guard seconds >= (stage == .asleep ? 60 : 0), seconds > 0 else { return nil }
            let beats = heart.filter { sample in sample.value > 0 && spans.contains { $0.start <= sample.timestamp && sample.timestamp < $0.end } }.map(\.value)
            return Stage(stage: stage, seconds: seconds, share: stage == .awake || total <= 0 ? nil : seconds / total, count: spans.count,
                         longest: spans.map(\.duration).max() ?? 0, heart: beats.isEmpty ? nil : beats.reduce(0, +) / Double(beats.count))
        }
        firstDeep = runs(["profond"]).first?.start.timeIntervalSince(first)
        let dreams = runs(["paradoxal"])
        firstREM = dreams.first?.start.timeIntervalSince(first)
        cycles = dreams.isEmpty ? nil : 1 + zip(dreams, dreams.dropFirst()).filter { $1.start.timeIntervalSince($0.end) >= 30 * 60 }.count
    }

    /// La nuit de chaque jour de réveil : la plus longue d'au moins trois heures, de la plus ancienne à la plus récente.
    public static func nights(_ episodes: [SleepRecoveryMath.Episode], calendar: Calendar = .current) -> [SleepRecoveryMath.Episode] {
        let long = episodes.filter { $0.duration >= SleepRecoveryMath.minEpisodeSeconds }
        return Dictionary(grouping: long) { calendar.startOfDay(for: $0.end) }.values
            .compactMap { $0.max { $0.totalSleepSeconds < $1.totalSleepSeconds } }.sorted { $0.end < $1.end }
    }

    /// Autres périodes de sommeil des 24 h qui se terminent 12 h après le réveil.
    public static func naps(around night: SleepRecoveryMath.Episode, in episodes: [SleepRecoveryMath.Episode], excluding nights: [SleepRecoveryMath.Episode]) -> [SleepRecoveryMath.Episode] {
        let window = DateInterval(start: night.end.addingTimeInterval(-12 * 3_600), end: night.end.addingTimeInterval(12 * 3_600))
        return episodes.filter { window.contains($0.end) && !nights.contains($0) && $0.totalSleepSeconds >= 5 * 60 }
    }

    /// Secondes depuis minuit du jour du réveil : négatif pour un coucher de la veille.
    public static func clock(_ date: Date, wakingDay end: Date, calendar: Calendar = .current) -> TimeInterval {
        date.timeIntervalSince(calendar.startOfDay(for: end))
    }
}
