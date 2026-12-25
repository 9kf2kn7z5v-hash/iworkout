import Foundation

/// Lien entre vitesse, durée et VO₂max pour la course à pied (Daniels et Gilbert, 1979).
///
/// - Coût à plat : VO₂ = −4,60 + 0,182258·v + 0,000104·v², v en m/min, VO₂ en mL/kg/min.
/// - Part de VO₂max tenable pendant t minutes :
///   0,8 + 0,1894393·e^(−0,012778·t) + 0,2989558·e^(−0,1932605·t).
///
/// La « VO₂max efficace » obtenue résume une performance : elle inclut l'économie de
/// course et ne remplace pas une mesure en laboratoire. Établie sur des coureurs
/// entraînés, la relation est moins sûre au-delà du semi-marathon chez l'amateur.
public enum AerobicModel {
    /// Consommation de repos, en mL/kg/min.
    static let resting = 3.5

    public static func cost(metersPerMinute v: Double) -> Double { -4.60 + 0.182258 * v + 0.000104 * v * v }

    public static func sustainableFraction(minutes t: Double) -> Double {
        0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
    }

    /// Vitesse à plat (m/min) dont le coût vaut `vo2`.
    public static func speed(cost vo2: Double) -> Double? {
        let discriminant = 0.182258 * 0.182258 + 4 * 0.000104 * (vo2 + 4.60)
        guard vo2.isFinite, discriminant > 0 else { return nil }
        let value = (-0.182258 + discriminant.squareRoot()) / (2 * 0.000104)
        return value > 0 ? value : nil
    }

    /// VO₂max efficace d'une performance. `meters` est la distance plate équivalente.
    public static func index(meters: Double, seconds: Double) -> Double? {
        guard meters.isFinite, seconds.isFinite, meters > 0, seconds >= 180 else { return nil }
        let minutes = seconds / 60
        let value = cost(metersPerMinute: meters / minutes) / sustainableFraction(minutes: minutes)
        return (15...95).contains(value) ? value : nil
    }

    /// Temps sur une distance plate pour une VO₂max efficace donnée.
    public static func seconds(meters: Double, index: Double) -> Double? {
        guard meters > 0, (15...95).contains(index) else { return nil }
        // Le temps cherché est encadré par 7 et 0,8 m/s ; la fonction est monotone.
        var fast = meters / 7, slow = meters / 0.8
        for _ in 0..<60 {
            let middle = (fast + slow) / 2
            let needed = cost(metersPerMinute: meters / (middle / 60)) / sustainableFraction(minutes: middle / 60)
            if needed > index { fast = middle } else { slow = middle }
        }
        let value = (fast + slow) / 2
        return value.isFinite ? value : nil
    }

    /// Part de la réserve cardiaque utilisée, assimilée à la part de réserve de VO₂.
    public static func reserve(heart: Double, resting: Double, maximum: Double) -> Double? {
        guard heart.isFinite, maximum - resting >= TrimpCalculator.minHrRangeBpm else { return nil }
        return (heart - resting) / (maximum - resting)
    }

    /// Fréquence cardiaque moyenne observée rapportée à celle attendue d'un effort
    /// maximal de même durée. 1 : effort maximal ; 0,75 : sortie facile.
    public static func effortLevel(meanHeart: Double, seconds: Double, resting: Double, maximum: Double) -> Double? {
        guard seconds > 0, let used = reserve(heart: meanHeart, resting: resting, maximum: maximum), used > 0 else { return nil }
        return used / sustainableFraction(minutes: seconds / 60)
    }
}

/// Estimation de la forme aérobie tirée du seul rapport allure/fréquence cardiaque.
public struct PulseFitness: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    /// VO₂max efficace apparente, avant calage sur les performances.
    public let value: Double
    /// Durée exploitée, réduite par forte chaleur.
    public let weight: Double

    /// Bornes de réserve cardiaque où la relation est à peu près linéaire.
    static let usableReserve = 0.55...0.93

    /// Nil si moins de dix minutes exploitables après l'échauffement.
    public init?(_ digest: SessionDigest, resting: Double, maximum: Double) {
        guard digest.isRun, digest.setting != .indoor, digest.hasReliableHeart else { return nil }
        var sum = 0.0, seconds = 0.0
        for band in digest.pulseBands where band.seconds >= 60 && band.meters > 0 {
            guard let used = AerobicModel.reserve(heart: Double(band.bpm) + 2.5, resting: resting, maximum: maximum),
                  Self.usableReserve.contains(used) else { continue }
            let speed = band.meters / band.seconds * 60
            let estimate = (AerobicModel.cost(metersPerMinute: speed) - AerobicModel.resting) / used + AerobicModel.resting
            guard (15...95).contains(estimate) else { continue }
            sum += estimate * band.seconds
            seconds += band.seconds
        }
        guard seconds >= 600 else { return nil }
        id = digest.id
        date = digest.start
        value = sum / seconds
        // La chaleur élève la fréquence cardiaque à allure égale : la mesure compte moins.
        weight = min(seconds, 5_400) * ((digest.temperature ?? 15) > 24 ? 0.5 : 1)
    }
}

/// Évolution de la forme aérobie d'après les sorties ordinaires.
public struct AerobicTrend: Sendable {
    public struct Level: Sendable {
        public let value: Double
        public let runs: Int
        /// Écart type relatif de la moyenne.
        public let uncertainty: Double
    }

    public struct Point: Identifiable, Sendable {
        public let date: Date
        public let value: Double
        public let runs: Int
        public var id: Date { date }
    }

    public static let window: TimeInterval = 42 * 86_400
    static let halfLife: TimeInterval = 21 * 86_400

    /// De la plus ancienne à la plus récente.
    public let samples: [PulseFitness]

    public init(_ digests: [SessionDigest], settings: AppSettings) {
        let rest = Double(settings.restingHeartRateBpm), top = Double(settings.maxHeartRateBpm)
        samples = digests.compactMap { PulseFitness($0, resting: rest, maximum: top) }.sorted { $0.date < $1.date }
    }

    /// Forme sur les 42 jours précédant une date. Nil avec moins de trois sorties exploitables.
    public func level(at date: Date) -> Level? {
        let used = samples.filter { $0.date <= date && date.timeIntervalSince($0.date) <= Self.window }
        guard used.count >= 3 else { return nil }
        // Médiane d'abord : une sortie très perturbée ne doit pas tirer la moyenne.
        guard let middle = RunningMath.median(used.map(\.value)), middle > 0 else { return nil }
        let kept = used.filter { abs($0.value - middle) <= 0.18 * middle }
        guard kept.count >= 3 else { return nil }
        let weights = kept.map { $0.weight * pow(0.5, date.timeIntervalSince($0.date) / Self.halfLife) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        let mean = zip(kept, weights).reduce(0) { $0 + $1.0.value * $1.1 } / total
        let variance = zip(kept, weights).reduce(0) { $0 + pow($1.0.value - mean, 2) * $1.1 } / total
        let effective = total * total / weights.reduce(0) { $0 + $1 * $1 }
        // Plancher : deux sorties identiques n'excluent pas une erreur commune (capteur, terrain).
        return Level(value: mean, runs: kept.count, uncertainty: max(0.01, (variance / max(1, effective)).squareRoot() / mean))
    }

    /// Un point par semaine, là où les données suffisent.
    public func weekly(from start: Date, to end: Date) -> [Point] {
        var result: [Point] = [], date = end
        while date >= start {
            if let level = level(at: date) { result.append(Point(date: date, value: level.value, runs: level.runs)) }
            date = date.addingTimeInterval(-7 * 86_400)
        }
        return result.reversed()
    }
}
