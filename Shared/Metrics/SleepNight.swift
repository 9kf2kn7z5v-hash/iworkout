import Foundation

/// Dernière nuit, phase par phase, et son score estimé.
///
/// ESTIMATION propre à iWorkout, sans valeur médicale : les scores d'Apple, Garmin, Fitbit, Oura ou
/// WHOOP ne sont ni accessibles ni entièrement publiés. Le calcul reprend leurs critères communs :
/// - durée, 40 points : pleine à ton besoin (médiane de tes nuits, entre 7 et 9 h), nulle à 55 % ;
/// - régularité, 20 points : écart moyen du coucher et du lever à tes heures habituelles, pleine à
///   30 min, nulle à 2 h 30 ;
/// - continuité, 20 points : efficacité du sommeil (12) et réveils de plus de 5 min (8) ;
/// - phases, 10 points : part de profond et de paradoxal. Poids faible : la montre les estime mal ;
/// - récupération, 10 points : variabilité cardiaque de la nuit comparée à tes autres nuits.
/// Un critère impossible à mesurer est écarté, les autres gardent leurs proportions. Une nuit trop
/// courte plafonne le score, même parfaitement régulière et continue.
public struct SleepNight: Codable, Equatable, Sendable {
    public enum Stage: Int, Codable, CaseIterable, Sendable {
        /// `asleep` : sommeil réel, dont Santé ne précise pas la phase.
        case awake, rem, core, deep, asleep
        init?(_ name: String) {
            switch name {
            case "éveillé": self = .awake
            case "paradoxal": self = .rem
            case "essentiel": self = .core
            case "profond": self = .deep
            case "non spécifié": self = .asleep
            default: return nil
            }
        }
        public var label: String {
            switch self {
            case .awake: tr("éveillé")
            case .rem: tr("paradoxal")
            case .core: tr("lent")
            case .deep: tr("profond")
            case .asleep: tr("sans phase")
            }
        }
    }
    public struct Phase: Codable, Equatable, Sendable {
        public let stage: Stage
        public let start: Date
        public let end: Date
    }

    /// Une part du score : son poids, et ce qu'elle rapporte entre 0 et 1.
    public struct Criterion: Codable, Equatable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case duration, regularity, efficiency, wakes, stages, recovery }
        public let kind: Kind
        public let weight: Double
        public let value: Double
        public var id: Kind { kind }
        public var label: String {
            switch kind {
            case .duration: tr("Durée")
            case .regularity: tr("Régularité")
            case .efficiency: tr("Continuité")
            case .wakes: tr("Réveils longs")
            case .stages: tr("Profond et paradoxal")
            case .recovery: tr("Variabilité cardiaque")
            }
        }
    }

    public let start: Date
    public let end: Date
    public let asleep: TimeInterval
    public let phases: [Phase]
    public let score: Int
    /// Nil pour une nuit enregistrée avant que le détail du score soit gardé.
    public let criteria: [Criterion]?
    public var word: String { score >= 85 ? tr("excellent") : score >= 70 ? tr("bon") : score >= 50 ? tr("moyen") : tr("faible") }

    public init?(_ segments: [SleepRecoveryMath.SleepSegment], hrv: [MetricSample] = [], now: Date, calendar: Calendar = .current) {
        let nights = SleepRecoveryMath.episodes_from_segments(segments).filter { $0.duration >= SleepRecoveryMath.minEpisodeSeconds && $0.end <= now }
        guard let night = nights.filter({ now.timeIntervalSince($0.end) < 20 * 3_600 }).max(by: { $0.totalSleepSeconds < $1.totalSleepSeconds }) else { return nil }
        start = night.start
        end = night.end
        asleep = night.totalSleepSeconds
        let parts = SleepRecoveryMath.normalized_segments(segments).filter { $0.start >= night.start && $0.end <= night.end }
        phases = SleepRecoveryMath.bridged(parts)
            .compactMap { segment in Stage(segment.stageName).map { Phase(stage: $0, start: segment.start, end: segment.end) } }

        let others = nights.filter { $0.end < night.start }
        let need = others.count >= 7 ? min(9 * 3_600, max(7 * 3_600, RunningMath.median(others.map(\.totalSleepSeconds)) ?? 8 * 3_600)) : 8 * 3_600
        func part(_ value: Double, zero: Double, full: Double) -> Double { min(1, max(0, (value - zero) / (full - zero))) }
        /// Heures comptées depuis midi la veille du réveil : passer minuit ne les fait pas sauter.
        func bedtime(_ episode: SleepRecoveryMath.Episode) -> Double { episode.start.timeIntervalSince(calendar.startOfDay(for: episode.end)) + 12 * 3_600 }
        func waking(_ episode: SleepRecoveryMath.Episode) -> Double { episode.end.timeIntervalSince(calendar.startOfDay(for: episode.end)) + 12 * 3_600 }
        let recent = Array(others.sorted { $0.start < $1.start }.suffix(13))

        let duration = part(asleep, zero: need * 0.55, full: need)
        var criteria = [Criterion(kind: .duration, weight: 40, value: duration)]
        if recent.count >= 5, let bed = RunningMath.median(recent.map(bedtime)), let wake = RunningMath.median(recent.map(waking)) {
            criteria.append(Criterion(kind: .regularity, weight: 20, value: part((abs(bedtime(night) - bed) + abs(waking(night) - wake)) / 2, zero: 150 * 60, full: 30 * 60)))
        }
        // Un trou de mesure au milieu de la nuit compte comme de l'éveil, pas comme du sommeil.
        // Un vrai lever n'est plus du temps au lit : il compte une fois, comme un réveil long.
        let awake = max(night.stageSeconds["éveillé"] ?? 0, night.duration - asleep - (night.stageSeconds["indéterminé"] ?? 0))
        criteria.append(Criterion(kind: .efficiency, weight: 12, value: part(asleep / (asleep + awake), zero: 0.7, full: 0.92)))
        criteria.append(Criterion(kind: .wakes, weight: 8, value: part(Double(parts.filter { $0.stageName == "éveillé" && $0.end.timeIntervalSince($0.start) > 300 }.count + (night.breaks?.count ?? 0)), zero: 5, full: 1)))
        let deep = night.stageSeconds["profond"] ?? 0, rem = night.stageSeconds["paradoxal"] ?? 0
        if deep + rem + (night.stageSeconds["essentiel"] ?? 0) >= asleep * 0.8 { criteria.append(Criterion(kind: .stages, weight: 10, value: part((deep + rem) / asleep, zero: 0.1, full: 0.35))) }
        func variability(_ episode: SleepRecoveryMath.Episode) -> Double? {
            RunningMath.median(hrv.filter { $0.value.isFinite && $0.value > 0 && episode.contains($0.timestamp) }.map { log($0.value) })
        }
        let past = recent.compactMap(variability)
        if past.count >= 7, let current = variability(night) {
            let mean = past.reduce(0, +) / Double(past.count), spread = max(0.05, SessionRecords.standard_deviation(past))
            criteria.append(Criterion(kind: .recovery, weight: 10, value: part((current - mean) / spread, zero: -2, full: -0.25)))
        }
        let whole = criteria.reduce(0) { $0 + $1.weight * $1.value } / criteria.reduce(0) { $0 + $1.weight }
        self.criteria = criteria
        score = Int((100 * min(whole, 0.5 + 0.5 * duration)).rounded())
    }
}
