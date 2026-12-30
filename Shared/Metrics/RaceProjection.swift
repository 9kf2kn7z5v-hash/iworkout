import Foundation

/// Projection d'un temps de course, avec ses preuves et ses limites.
///
/// Cinq notions distinctes :
/// - **Record personnel** : le meilleur temps enregistré, quelle que soit sa date.
/// - **Niveau actuel** : ce que vaut la forme d'aujourd'hui sur cette distance, à plat.
/// - **Potentiel théorique** : la meilleure preuve récente, sans perte liée à l'endurance.
/// - **Projection réaliste** : le niveau actuel corrigé du volume, des sorties longues et de la fatigue.
/// - **Objectif ambitieux** : à mi-chemin entre la projection et le potentiel.
///
/// La projection n'est jamais plafonnée ni tirée vers le record : si elle est moins bonne,
/// les facteurs qui l'expliquent sont listés.
public struct RaceProjection: Identifiable, Sendable {
    public enum Direction: Sendable { case faster, slower, neutral, uncertain }

    public struct Factor: Identifiable, Sendable {
        public let title: String
        public let detail: String
        public let direction: Direction
        public var id: String { title }
    }

    public struct Reference: Identifiable, Sendable {
        public let performance: PhysiologyProfile.Performance
        /// Temps équivalent sur la distance visée, à plat.
        public let equivalent: TimeInterval
        public var id: String { performance.id }
    }

    public struct ConfidencePart: Identifiable, Sendable {
        public let title: String
        public let points: Int
        public let maximum: Int
        public let detail: String
        public var id: String { title }
    }

    public let target: Double
    public let record: RunningEffort?
    public let current: TimeInterval
    public let realistic: TimeInterval
    public let potential: TimeInterval
    public let ambitious: TimeInterval
    public let range: ClosedRange<TimeInterval>
    public let confidenceParts: [ConfidencePart]
    public let factors: [Factor]
    public let references: [Reference]
    public var id: Double { target }

    public var confidence: Int { confidenceParts.reduce(0) { $0 + $1.points } }
    public var confidenceLabel: String { confidence >= 70 ? tr("Élevée") : confidence >= 45 ? tr("Modérée") : tr("Faible") }
    /// Écart avec le record, positif si la projection est plus lente.
    public var gap: TimeInterval? { record.map { realistic - $0.seconds } }
}

public struct RaceProjector: Sendable {
    public static let targets: [Double] = [5_000, 10_000, 15_000, 21_097.5, 42_195]
    static let weeks = 8.0

    public let profile: PhysiologyProfile
    public let load: TrainingLoad
    private let runs: [SessionDigest]
    private let appleIndex: Double?
    private let now: Date

    public init(_ digests: [SessionDigest], settings: AppSettings, profile: PhysiologyProfile? = nil, load: TrainingLoad? = nil, now: Date) {
        self.now = now
        runs = digests.filter { $0.isRun && $0.end <= now }.sorted { $0.start > $1.start }
        let profile = profile ?? PhysiologyProfile(digests, settings: settings, now: now)
        self.profile = profile
        self.load = load ?? TrainingLoad(digests, settings: settings, thresholdHeart: profile.thresholdHeart, now: now)
        appleIndex = runs.first { $0.vo2max != nil && now.timeIntervalSince($0.start) < 60 * 86_400 }?.vo2max
    }

    public func projections() -> [RaceProjection] { Self.targets.compactMap(projection) }

    /// Nil sans course extérieure exploitable sur les 90 derniers jours.
    public func projection(_ target: Double) -> RaceProjection? {
        guard let index = profile.index else { return nil }
        let slope = profile.enduranceSlope
        func time(_ value: Double, _ slope: Double) -> TimeInterval? {
            AerobicModel.seconds(meters: target, index: value * PhysiologyProfile.endurance(slope, meters: target))
        }
        guard let current = time(index, slope) else { return nil }

        let record = runs.flatMap(\.efforts).filter { $0.target == .meters(target) }.min { $0.seconds < $1.seconds }
        let recent = profile.performances.filter {
            $0.isMaximal && now.timeIntervalSince($0.effort.sessionDate) <= PhysiologyProfile.recentDays * 86_400
        }
        let weekly = kilometers(before: now)
        let longest = runs.filter { now.timeIntervalSince($0.start) <= Self.weeks * 7 * 86_400 }.map(\.meters).max() ?? 0

        // Corrections de la projection réaliste. L'effet du volume sur marathon vient d'une étude ;
        // les deux autres sont des hypothèses de l'app, volontairement faibles.
        let enduranceGap = target >= 15_000 ? 0.04 * max(0, 0.7 - longest / target) / 0.7 : 0
        let fatigue = min(0.02, max(0, (load.ratio ?? 1) - 1.2) * 0.04)
        var realistic = current * (1 + fatigue)
        var marathonModel: TimeInterval?
        if target > 21_097.5, let half = AerobicModel.seconds(meters: 21_097.5, index: index * PhysiologyProfile.endurance(slope, meters: 21_097.5)) {
            // Vickers et Vertosick, 2016 : vitesse de Riegel (exposant 1,07) et volume hebdomadaire.
            let riegel = target / (half * pow(target / 21_097.5, 1.07))
            let speed = 0.16018617 + 0.83076202 * riegel + 0.06423826 * (weekly / UnitConversion.kilometers_per_mile / 10)
            marathonModel = target / speed
            realistic = max(current, target / speed) * (1 + fatigue)
        } else {
            realistic *= 1 + enduranceGap
        }

        let best = recent.map { $0.index / PhysiologyProfile.endurance(slope, meters: $0.effort.meters) }.max() ?? 0
        let high = max(index * (1 + min(0.05, profile.uncertainty)), best)
        let potential = min(current, time(high, max(0, slope)) ?? current)

        let model = target <= 10_000 ? 0.012 : target <= 15_000 ? 0.014 : target <= 21_097.5 ? 0.018 : 0.035
        let spread = (profile.uncertainty * profile.uncertainty + model * model).squareRoot()
        let lower = realistic * (1 - spread), upper = realistic * (1 + spread + fatigue + enduranceGap)

        let references = profile.performances.filter { now.timeIntervalSince($0.effort.sessionDate) <= PhysiologyProfile.recentDays * 86_400 }
            .compactMap { item -> RaceProjection.Reference? in
                let base = item.index / PhysiologyProfile.endurance(slope, meters: item.effort.meters)
                return time(base, slope).map { .init(performance: item, equivalent: $0) }
            }
            .sorted { a, b in
                if a.performance.isMaximal != b.performance.isMaximal { return a.performance.isMaximal }
                return a.equivalent < b.equivalent
            }.prefix(5)

        return RaceProjection(
            target: target, record: record, current: current, realistic: realistic, potential: min(potential, realistic),
            ambitious: (realistic + min(potential, realistic)) / 2, range: lower...upper,
            confidenceParts: confidence(target, recent: recent, longest: longest),
            factors: factors(target, record: record, realistic: realistic, recent: recent, weekly: weekly, longest: longest,
                             fatigue: fatigue, enduranceGap: enduranceGap, marathonModel: marathonModel),
            references: Array(references))
    }

    /// Kilomètres courus par semaine sur les huit semaines précédant une date.
    public func kilometers(before date: Date) -> Double {
        let span = Self.weeks * 7 * 86_400
        return runs.filter { $0.start <= date && date.timeIntervalSince($0.start) <= span }.reduce(0) { $0 + $1.meters } / 1000 / Self.weeks
    }

    // MARK: - Confiance

    private func confidence(_ target: Double, recent: [PhysiologyProfile.Performance], longest: Double) -> [RaceProjection.ConfidencePart] {
        let nearest = recent.min { abs(log($0.effort.meters / target)) < abs(log($1.effort.meters / target)) }
        let distance: (Int, String) = {
            guard let nearest else { return (0, tr("Aucun effort proche du maximum en 90 jours")) }
            let gap = abs(log(nearest.effort.meters / target))
            let label = tr("Effort le plus proche : \(SessionRecords.distanceLabel(nearest.effort.meters))")
            return (gap <= log(1.34) ? 40 : gap <= log(2.2) ? 28 : gap <= log(4.3) ? 15 : 6, label)
        }()
        let age = recent.map { now.timeIntervalSince($0.effort.sessionDate) / 86_400 }.min()
        let freshness = age.map { Int((20 * pow(0.5, $0 / 60)).rounded()) } ?? 0
        let level = profile.trend.level(at: now)
        let tracking = level.map { min(20, $0.runs * 2 + (profile.calibration == nil ? 0 : 6)) } ?? 0
        let ratio = min(1, longest / target / 0.8)
        return [
            .init(title: tr("Effort comparable"), points: distance.0, maximum: 40, detail: distance.1),
            .init(title: tr("Fraîcheur"), points: freshness, maximum: 20,
                  detail: age.map { tr("Dernier effort soutenu il y a \(Int($0)) j") } ?? tr("Aucun effort récent")),
            .init(title: tr("Suivi cardiaque"), points: tracking, maximum: 20,
                  detail: level.map { tr("\($0.runs) sorties exploitables en 42 jours") } ?? tr("Trop peu de sorties avec fréquence cardiaque")),
            .init(title: tr("Endurance spécifique"), points: Int((20 * ratio).rounded()), maximum: 20,
                  detail: longest > 0 ? tr("Plus longue sortie en 8 semaines : \(Formatters.distance_string(meters: longest))") : tr("Aucune sortie en 8 semaines")),
        ]
    }

    // MARK: - Explications

    private func factors(_ target: Double, record: RunningEffort?, realistic: TimeInterval, recent: [PhysiologyProfile.Performance],
                         weekly: Double, longest: Double, fatigue: Double, enduranceGap: Double,
                         marathonModel: TimeInterval?) -> [RaceProjection.Factor] {
        var result: [RaceProjection.Factor] = []
        func number(_ value: Double, _ decimals: Int = 0) -> String { Formatters.number_string(value, decimals: decimals) }
        if let record {
            let days = Int(now.timeIntervalSince(record.sessionDate) / 86_400)
            if days > 45, let then = profile.trend.level(at: record.sessionDate.addingTimeInterval(14 * 86_400)) ?? profile.trend.level(at: record.sessionDate),
               let today = profile.trend.level(at: now) {
                let change = 100 * (today.value / then.value - 1)
                if abs(change) < 1 {
                    result.append(.init(title: tr("Forme aérobie"), detail: tr("À fréquence cardiaque égale, ton allure est la même qu’à l’époque du record."), direction: .neutral))
                } else {
                    result.append(.init(title: tr("Forme aérobie"),
                                        detail: tr("D’après la relation allure/fréquence cardiaque, ta forme est \(number(abs(change), 1)) % \(change > 0 ? tr("au-dessus") : tr("en dessous")) de celle de l’époque du record."),
                                        direction: change > 0 ? .faster : .slower))
                }
            }
            let before = kilometers(before: record.sessionDate)
            if days > 45, before > 5, abs(weekly / before - 1) >= 0.15 {
                result.append(.init(title: tr("Volume"),
                                    detail: tr("\(number(weekly)) km par semaine sur les 8 dernières semaines, contre \(number(before)) avant le record."),
                                    direction: weekly > before ? .faster : .slower))
            }
        }
        if let nearest = recent.min(by: { abs(log($0.effort.meters / target)) < abs(log($1.effort.meters / target)) }) {
            let label = SessionRecords.distanceLabel(nearest.effort.meters)
            let date = nearest.effort.sessionDate.formatted(.dateTime.locale(.app).day().month(.wide))
            let near = abs(log(nearest.effort.meters / target)) <= log(1.34)
            result.append(.init(title: tr("Effort récent"),
                                detail: tr("\(label) en \(Formatters.duration_string(seconds: nearest.effort.seconds)) le \(date), couru près du maximum.") +
                                    (near ? "" : tr(" Cette distance reste éloignée de l’objectif : l’extrapolation élargit la fourchette.")),
                                direction: near ? .neutral : .uncertain))
        } else {
            result.append(.init(title: tr("Pas d’effort de référence"),
                                detail: tr("Aucune course proche du maximum depuis 90 jours. La projection repose sur l’allure de tes sorties à fréquence cardiaque connue."),
                                direction: .uncertain))
        }
        if target >= 15_000 {
            let covered = longest / target
            result.append(.init(title: tr("Sortie longue"),
                                detail: longest > 0 ? tr("\(Formatters.distance_string(meters: longest)) au plus en 8 semaines, soit \(number(100 * min(1, covered))) % de la distance.") : tr("Aucune sortie en 8 semaines."),
                                direction: covered >= 0.7 ? .neutral : .slower))
        }
        if let marathonModel {
            result.append(.init(title: tr("Volume et marathon"),
                                detail: tr("Avec \(number(weekly)) km par semaine, le modèle de Vickers et Vertosick donne \(Formatters.duration_string(seconds: marathonModel)). Dans leur étude, la règle de Riegel était trop optimiste d’au moins 10 minutes pour la moitié des coureurs."),
                                direction: weekly >= 60 ? .neutral : .slower))
        }
        if let ratio = load.ratio {
            if ratio > 1.2 {
                result.append(.init(title: tr("Fatigue"), detail: tr("Ta charge des derniers jours dépasse de \(number(100 * (ratio - 1))) % ton niveau habituel."), direction: .slower))
            } else if ratio < 0.6 {
                result.append(.init(title: tr("Fraîcheur"), detail: tr("Charge récente faible : tu es reposé, mais la forme s’entretient peu."), direction: .neutral))
            }
        }
        if profile.enduranceSamples >= 3, abs(profile.enduranceSlope) >= 0.01, target >= 15_000 {
            result.append(.init(title: tr("Tenue sur la durée"),
                                detail: profile.enduranceSlope < 0 ? tr("Tes efforts longs valent un peu moins que tes efforts courts.") : tr("Tu tiens mieux que la moyenne sur les longues distances."),
                                direction: profile.enduranceSlope < 0 ? .slower : .faster))
        }
        if let appleIndex, let index = profile.index, let time = AerobicModel.seconds(meters: target, index: appleIndex) {
            result.append(.init(title: tr("VO₂max Apple"),
                                detail: tr("\(number(appleIndex, 1)) mL/kg/min, soit \(Formatters.duration_string(seconds: time)) selon le modèle. Comparaison seulement : cette valeur n’entre pas dans le calcul (\(number(index, 1)) d’après tes courses)."),
                                direction: .neutral))
        }
        return result
    }
}
