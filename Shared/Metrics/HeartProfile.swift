import Foundation

/// FC de repos et FC maximale tirées des mesures de l'utilisateur, avec leur origine.
/// Une valeur sans mesure suffisante reste nil : elle n'est jamais inventée.
public struct HeartProfile: Hashable, Sendable {
    public struct Resting: Hashable, Sendable {
        public let bpm: Int
        /// Jours mesurés parmi les 28 derniers.
        public let days: Int
    }

    public enum Maximum: Hashable, Sendable {
        /// Battement le plus haut tenu 30 secondes au total dans une séance.
        case measured(bpm: Int, session: UUID, date: Date)
        /// Aucune séance n'est montée assez haut : formule de Tanaka, avec le plus haut battement tenu s'il existe.
        case age(bpm: Int, years: Int, highest: Int?)

        public var bpm: Int {
            switch self {
            case .measured(let bpm, _, _), .age(let bpm, _, _): bpm
            }
        }
    }

    public let resting: Resting?
    public let maximum: Maximum?

    static let restingDays = 28
    static let minimumRestingDays = 5
    static let heldSeconds = 30.0
    static let maximumDays = 730.0
    /// Au-delà de cet écart avec la deuxième séance la plus haute, le pic vient sans doute du capteur.
    static let isolatedGap = 5
    /// Sous cette part de l'estimation par l'âge, aucune séance n'a approché le maximum.
    static let nearMaximum = 0.95

    public init(_ digests: [SessionDigest], wellness: [WellnessDay], ageYears: Int?, now: Date = Date()) {
        resting = Self.resting(wellness, now: now)
        maximum = Self.maximum(digests, ageYears: ageYears, now: now)
    }

    /// Médiane des quatre dernières semaines : une mauvaise nuit ne la déplace pas.
    static func resting(_ wellness: [WellnessDay], now: Date) -> Resting? {
        let first = now.addingTimeInterval(-Double(restingDays) * 86_400)
        let values = wellness.filter { $0.day > first && $0.day <= now }.compactMap(\.restingHeart).filter { (25...120).contains($0) }.sorted()
        guard values.count >= minimumRestingDays else { return nil }
        let middle = values.count / 2
        let median = values.count % 2 == 1 ? values[middle] : (values[middle - 1] + values[middle]) / 2
        return Resting(bpm: Int(median.rounded()), days: values.count)
    }

    static func maximum(_ digests: [SessionDigest], ageYears: Int?, now: Date) -> Maximum? {
        var peaks: [(bpm: Int, digest: SessionDigest)] = []
        for digest in digests where digest.start <= now && now.timeIntervalSince(digest.start) <= maximumDays * 86_400 {
            if let bpm = held(digest) { peaks.append((bpm, digest)) }
        }
        peaks.sort { a, b in a.bpm == b.bpm ? a.digest.start > b.digest.start : a.bpm > b.bpm }
        // Un seul pic loin au-dessus de tous les autres n'est pas retenu.
        let best = peaks.count >= 2 && peaks[0].bpm - peaks[1].bpm > isolatedGap ? peaks[1] : peaks.first
        let estimate = ageYears.flatMap { (10...100).contains($0) ? HeartRateZones.estimated_max_heart_rate_bpm(age_years: $0) : nil }
        if let estimate, let ageYears, Double(best?.bpm ?? 0) < nearMaximum * estimate {
            return .age(bpm: Int(estimate.rounded()), years: ageYears, highest: best?.bpm)
        }
        // Sans âge connu, un footing tranquille ne dit rien du maximum.
        guard let best, estimate != nil || best.bpm >= 160 else { return nil }
        return .measured(bpm: best.bpm, session: best.digest.id, date: best.digest.start)
    }

    static func held(_ digest: SessionDigest) -> Int? {
        var seconds = 0.0
        for (bpm, time) in digest.heartSeconds.sorted(by: { $0.key > $1.key }) where bpm <= 220 {
            seconds += time
            if seconds >= heldSeconds { return bpm }
        }
        return nil
    }

    /// Réglages mis à jour, ou nil si rien ne change. Un battement d'écart au repos est ignoré :
    /// toute la charge serait recalculée chaque matin pour rien.
    public func applied(to settings: AppSettings) -> AppSettings? {
        guard settings.manualHeartProfile != true else { return nil }
        var result = settings
        if let resting, abs(resting.bpm - settings.restingHeartRateBpm) > 1 { result.restingHeartRateBpm = resting.bpm }
        if let maximum { result.maxHeartRateBpm = maximum.bpm }
        // Des mesures incohérentes rendraient la charge incalculable.
        guard Double(result.maxHeartRateBpm - result.restingHeartRateBpm) >= TrimpCalculator.minHrRangeBpm else { return nil }
        return result == settings ? nil : result
    }
}
