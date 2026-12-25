import Foundation

/// Repères physiologiques déduits de l'historique. Chacun indique d'où il vient ;
/// rien n'est rempli quand les données ne suffisent pas.
public struct PhysiologyProfile: Sendable {
    public enum Basis: String, Sendable {
        case performances = "Efforts proches du maximum"
        case calibrated = "Efforts et relation allure/fréquence cardiaque"
        case pulse = "Relation allure/fréquence cardiaque"
        case floor = "Meilleurs efforts connus, niveau minimal"
        case theory = "Part théorique de la réserve cardiaque"
    }

    /// Un effort et ce qu'il vaut une fois corrigé du relief.
    public struct Performance: Identifiable, Sendable {
        public let effort: RunningEffort
        /// VO₂max efficace.
        public let index: Double
        /// Niveau d'effort (1 : maximal). Nil sans fréquence cardiaque ni type déclaré.
        public let level: Double?
        public let isRace: Bool
        public var id: String { effort.id }
        /// Course déclarée, ou fréquence cardiaque d'un effort maximal de cette durée.
        public var isMaximal: Bool { isRace || (level ?? 0) >= PhysiologyProfile.maximalLevel(seconds: effort.seconds) }
    }

    /// Modèle vitesse critique : distance = réserve + vitesse critique × durée.
    public struct Critical: Sendable {
        /// Vitesse (m/s) ou puissance (W) tenable longtemps sans dérive.
        public let value: Double
        /// Réserve au-dessus : mètres ou joules.
        public let reserve: Double
        public let durations: [Int]
        /// Écart moyen du modèle aux points, en %.
        public let error: Double
    }

    /// En dessous, l'allure ne montre pas ce que tu vaux : une séance au seuil reste sous
    /// cette limite. Elle baisse pour les efforts courts, où la fréquence cardiaque met une
    /// part notable de la durée à monter.
    public static func maximalLevel(seconds: Double) -> Double { 0.97 - 25 / max(180, seconds) }
    public static let recentDays = 90.0

    public let now: Date
    /// VO₂max efficace actuelle, ramenée à 10 km, et son incertitude relative.
    public let index: Double?
    public let uncertainty: Double
    public let basis: Basis?
    /// Rapport entre performances et forme déduite de la fréquence cardiaque. Propre à chacun.
    public let calibration: Double?
    public let trend: AerobicTrend
    /// Meilleur effort de chaque séance, toutes dates.
    public let performances: [Performance]
    /// Pente de la VO₂max efficace selon ln(distance). 0 : tenue conforme au modèle ; négatif : moins bonne sur le long.
    public let enduranceSlope: Double
    public let enduranceSamples: Int

    /// Vitesse maximale aérobie et allure tenable une heure, en m/s à plat.
    public let aerobicSpeed: Double?
    public let thresholdSpeed: Double?
    public let thresholdHeart: Double?
    public let thresholdHeartBasis: Basis?
    public let criticalSpeed: Critical?
    public let criticalPower: Critical?

    public init(_ digests: [SessionDigest], settings: AppSettings, now: Date) {
        self.now = now
        let runs = digests.filter { $0.isRun && $0.end <= now }
        let trend = AerobicTrend(runs, settings: settings)
        self.trend = trend
        let performances = Self.performances(runs, settings: settings)
        self.performances = performances

        // Calage : ce que vaut réellement un effort maximal par rapport à la forme estimée
        // par la fréquence cardiaque à la même époque.
        let anchors = performances.filter(\.isMaximal).compactMap { item -> (ratio: Double, weight: Double, meters: Double)? in
            guard let level = trend.level(at: item.effort.sessionDate.addingTimeInterval(14 * 86_400)) ?? trend.level(at: item.effort.sessionDate) else { return nil }
            let ratio = item.index / level.value
            guard (0.75...1.35).contains(ratio) else { return nil }
            return (ratio, (item.isRace ? 2 : 1) * pow(0.5, now.timeIntervalSince(item.effort.sessionDate) / (365 * 86_400)), item.effort.meters)
        }
        func scale(_ slope: Double) -> Double? {
            let values = anchors.map { (ratio: $0.ratio / Self.endurance(slope, meters: $0.meters), weight: $0.weight) }
            guard let middle = RunningMath.median(values.map(\.ratio)) else { return nil }
            let kept = values.filter { abs($0.ratio - middle) <= 0.1 * middle }
            let weight = kept.reduce(0) { $0 + $1.weight }
            return weight > 0 ? kept.reduce(0) { $0 + $1.ratio * $1.weight } / weight : nil
        }
        let slope = Self.endurance(performances, trend: trend, calibration: scale(0))
        enduranceSlope = slope.value
        enduranceSamples = slope.samples
        let calibration = scale(slope.value)
        self.calibration = calibration

        // Forme actuelle : efforts récents proches du maximum et tendance cardiaque calée,
        // pondérés par l'inverse de leur variance.
        struct Evidence { let value: Double, sigma: Double }
        let recent = performances.filter { $0.isMaximal && now.timeIntervalSince($0.effort.sessionDate) <= Self.recentDays * 86_400 }
            .sorted { $0.index > $1.index }.prefix(3)
        var evidence = recent.map { Evidence(value: $0.index / Self.endurance(slope.value, meters: $0.effort.meters), sigma: Self.sigma($0, now: now)) }
        let measured = !evidence.isEmpty
        if let level = trend.level(at: now) {
            let sigma = (level.uncertainty * level.uncertainty + pow(calibration == nil ? 0.07 : 0.025, 2)).squareRoot()
            // Sans calage, la tendance seule sert d'ordre de grandeur, jamais face à une vraie performance.
            if calibration != nil || !measured { evidence.append(Evidence(value: level.value * (calibration ?? 1), sigma: sigma)) }
        }
        if !evidence.isEmpty {
            let weights = evidence.map { 1 / ($0.sigma * $0.sigma) }
            let total = weights.reduce(0, +)
            let mean = zip(evidence, weights).reduce(0) { $0 + $1.0.value * $1.1 } / total
            let spread = (zip(evidence, weights).reduce(0) { $0 + pow($1.0.value / mean - 1, 2) * $1.1 } / total).squareRoot()
            index = mean
            uncertainty = max((1 / total).squareRoot(), spread)
            basis = evidence.count > recent.count ? (measured || calibration != nil ? .calibrated : .pulse) : .performances
        } else if let best = performances.filter({ now.timeIntervalSince($0.effort.sessionDate) <= Self.recentDays * 86_400 }).max(by: { $0.index < $1.index }) {
            // Aucun effort maximal reconnu, pas de fréquence cardiaque : valeur minimale seulement.
            index = best.index
            uncertainty = 0.06
            basis = .floor
        } else {
            index = nil
            uncertainty = 1
            basis = nil
        }

        if let index {
            aerobicSpeed = AerobicModel.speed(cost: index).map { $0 / 60 }
            let threshold = AerobicModel.speed(cost: index * AerobicModel.sustainableFraction(minutes: 60)).map { $0 / 60 }
            thresholdSpeed = threshold
            let found = Self.thresholdHeart(speed: threshold, runs: runs, performances: performances, settings: settings, now: now)
            thresholdHeart = found.value
            thresholdHeartBasis = found.basis
        } else {
            aerobicSpeed = nil
            thresholdSpeed = nil
            thresholdHeart = nil
            thresholdHeartBasis = nil
        }
        let window = runs.filter { now.timeIntervalSince($0.start) <= Self.recentDays * 86_400 }
        criticalSpeed = Self.critical(Self.best(window.map(\.distanceCurve)), isEnergy: false)
        criticalPower = Self.critical(Self.best(window.map { $0.powerCurve }), isEnergy: true)
    }

    // MARK: - Performances

    /// Pour chaque séance, l'effort de 3 à 42 km qui vaut le plus, maximal de préférence.
    static func performances(_ runs: [SessionDigest], settings: AppSettings) -> [Performance] {
        let rest = Double(settings.restingHeartRateBpm), top = Double(settings.maxHeartRateBpm)
        return runs.compactMap { run -> Performance? in
            guard run.setting != .indoor else { return nil }
            let candidates = run.efforts.compactMap { effort -> Performance? in
                guard effort.target.isDistance, (3_000...42_195).contains(effort.meters),
                      let index = AerobicModel.index(meters: effort.context?.equivalentMeters ?? effort.meters, seconds: effort.seconds) else { return nil }
                let level = effort.context?.meanHeart.flatMap {
                    AerobicModel.effortLevel(meanHeart: $0, seconds: effort.seconds, resting: rest, maximum: top)
                }
                // Une course n'est un effort maximal que sur l'essentiel de sa distance.
                let race = run.intent == .race && effort.meters >= 0.8 * run.meters
                return Performance(effort: effort, index: index, level: level, isRace: race)
            }
            let maximal = candidates.filter(\.isMaximal)
            return (maximal.isEmpty ? candidates : maximal).max { $0.index < $1.index }
        }
    }

    /// Part de la VO₂max efficace conservée à une distance, 10 km servant de repère.
    public static func endurance(_ slope: Double, meters: Double) -> Double { 1 + slope * log(meters / 10_000) }

    /// Écart type relatif attribué à une performance : mesure, ancienneté, effort incertain.
    static func sigma(_ item: Performance, now: Date) -> Double {
        let age = max(0, now.timeIntervalSince(item.effort.sessionDate) / 86_400)
        let measure = item.effort.source == .summary ? 0.02 : item.effort.source == .gps ? 0.012 : 0.008
        let ageing = 0.012 * age / 30
        let effort = item.isRace ? 0.012 : 0.02
        return (0.012 * 0.012 + measure * measure + ageing * ageing + effort * effort).squareRoot()
    }

    /// Pente personnelle selon la distance, rapprochée de zéro quand les preuves sont rares.
    private static func endurance(_ performances: [Performance], trend: AerobicTrend, calibration: Double?) -> (value: Double, samples: Int) {
        let points = performances.filter(\.isMaximal).compactMap { item -> (x: Double, y: Double)? in
            // La forme de l'époque est retirée, sinon une progression passerait pour de l'endurance.
            guard let calibration, let level = trend.level(at: item.effort.sessionDate.addingTimeInterval(14 * 86_400)) ?? trend.level(at: item.effort.sessionDate) else { return nil }
            return (log(item.effort.meters / 10_000), item.index / (level.value * calibration))
        }
        guard points.count >= 3, let low = points.map(\.x).min(), let high = points.map(\.x).max(), high - low >= log(2) else { return (0, points.count) }
        let mx = points.reduce(0) { $0 + $1.x } / Double(points.count), my = points.reduce(0) { $0 + $1.y } / Double(points.count)
        let variance = points.reduce(0) { $0 + pow($1.x - mx, 2) }
        guard variance > 0 else { return (0, points.count) }
        let raw = points.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) } / variance
        let count = Double(points.count)
        return (min(0.03, max(-0.08, raw * count / (count + 4))), points.count)
    }

    // MARK: - Seuil

    private static func thresholdHeart(speed: Double?, runs: [SessionDigest], performances: [Performance],
                                       settings: AppSettings, now: Date) -> (value: Double?, basis: Basis?) {
        let rest = Double(settings.restingHeartRateBpm), range = Double(settings.maxHeartRateBpm) - rest
        // Fréquence cardiaque réellement tenue dans des efforts maximaux de 30 à 80 minutes.
        let held = performances.filter {
            $0.isMaximal && (1_800...4_800).contains($0.effort.seconds) && now.timeIntervalSince($0.effort.sessionDate) <= 540 * 86_400
        }.compactMap { item -> Double? in
            guard let heart = item.effort.context?.meanHeart else { return nil }
            let shift = AerobicModel.sustainableFraction(minutes: 60) - AerobicModel.sustainableFraction(minutes: item.effort.seconds / 60)
            return heart + shift * range
        }
        if let value = RunningMath.median(held) { return (value, .performances) }
        // Sinon, fréquence cardiaque où la vitesse à plat atteint l'allure au seuil.
        if let speed {
            var bands: [Int: SessionDigest.PulseBand] = [:]
            for run in runs where now.timeIntervalSince(run.start) <= recentDays * 86_400 && run.setting != .indoor {
                for band in run.pulseBands {
                    bands[band.bpm, default: .init(bpm: band.bpm, seconds: 0, meters: 0)].seconds += band.seconds
                    bands[band.bpm]?.meters += band.meters
                }
            }
            let sorted = bands.values.filter { $0.seconds >= 180 }.sorted { $0.bpm < $1.bpm }
            for (a, b) in zip(sorted, sorted.dropFirst()) where b.bpm - a.bpm <= 10 {
                let va = a.meters / a.seconds, vb = b.meters / b.seconds
                if va <= speed, vb >= speed, vb > va {
                    return (Double(a.bpm) + 2.5 + (speed - va) / (vb - va) * Double(b.bpm - a.bpm), .pulse)
                }
            }
        }
        guard range >= TrimpCalculator.minHrRangeBpm else { return (nil, nil) }
        return (rest + AerobicModel.sustainableFraction(minutes: 60) * range, .theory)
    }

    // MARK: - Modèle critique

    static func best(_ curves: [[Int: Double]]) -> [Int: Double] {
        curves.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
    }

    /// Droite des meilleurs efforts de 3 à 20 minutes. Rejetée si la réserve ou l'écart sont invraisemblables.
    static func critical(_ curve: [Int: Double], isEnergy: Bool) -> Critical? {
        let points = curve.filter { (180...1_200).contains($0.key) && $0.value > 0 }.sorted { $0.key < $1.key }
            .map { (t: Double($0.key), y: isEnergy ? $0.value * Double($0.key) : $0.value) }
        guard points.count >= 3, let first = points.first, let last = points.last, last.t >= 2.5 * first.t else { return nil }
        let count = Double(points.count)
        let mt = points.reduce(0) { $0 + $1.t } / count, my = points.reduce(0) { $0 + $1.y } / count
        let variance = points.reduce(0) { $0 + pow($1.t - mt, 2) }
        let value = points.reduce(0) { $0 + ($1.t - mt) * ($1.y - my) } / variance
        let reserve = my - value * mt
        let error = 100 * points.reduce(0) { $0 + abs(($1.y - reserve - value * $1.t) / $1.y) } / count
        let plausible = isEnergy ? (80...600).contains(value) && (1_000...60_000).contains(reserve)
            : (1.5...7).contains(value) && (20...500).contains(reserve)
        guard plausible, error <= 4 else { return nil }
        return Critical(value: value, reserve: reserve, durations: points.map { Int($0.t) }, error: error)
    }
}
