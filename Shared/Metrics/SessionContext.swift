import Foundation

/// Place d'une séance dans l'historique. Tous les repères (seuils, fond, habitudes) sont ceux
/// de la date de la séance : rouvrir une ancienne sortie ne la juge pas avec la forme d'aujourd'hui.
public struct SessionContext: Sendable {
    /// Charge de la séance rapportée à la charge quotidienne habituelle.
    public enum Level: Sendable {
        case light, upkeep, building, demanding

        public init(ratio: Double) { self = ratio < 0.5 ? .light : ratio <= 1.5 ? .upkeep : ratio <= 3 ? .building : .demanding }

        public var label: String {
            switch self {
            case .light: tr("Séance légère")
            case .upkeep: tr("Séance d’entretien")
            case .building: tr("Séance de développement")
            case .demanding: tr("Séance très exigeante")
            }
        }
    }

    public struct Impact: Sendable {
        public let load: Double
        public let isEstimated: Bool
        /// Charge quotidienne moyenne sur 42 jours, la veille. Nil si l'historique est plus court.
        public let fitness: Double?
        /// Temps avant que la fatigue modélisée revienne au niveau habituel.
        public let recoveryHours: Double?
        public let intensity: TrainingLoad.Intensity
        public var ratio: Double? { fitness.map { load / $0 } }
        public var level: Level? { ratio.map(Level.init(ratio:)) }
    }

    /// Sorties du même type et de longueur proche, sur les six mois précédents.
    public struct Similar: Sendable {
        /// De la plus récente à la plus ancienne.
        public let sessions: [UUID]
        /// Écart à la médiane, en secondes par kilomètre plat. Négatif : plus rapide.
        public let pace: Double?
        public let heart: Double?
        /// Place par l'allure, cette séance comprise.
        public let rank: Int?
    }

    public struct Passage: Sendable {
        public let rank: Int
        public let count: Int
        /// Écart d'allure avec le meilleur des autres passages. Négatif : nouveau meilleur.
        public let toBest: Double
        public let toPrevious: Double
        public let previousDate: Date
        public let best: UUID
    }

    public struct HeartPace: Sendable {
        public let bpm: Double
        /// Secondes par kilomètre plat, contre la médiane des 42 jours précédents.
        public let gap: Double
        public let runs: Int
    }

    public struct Achievement: Identifiable, Sendable {
        public let effort: RunningEffort
        /// Place parmi les séances antérieures. 1 : record à cette date.
        public let rank: Int
        /// Meilleur d'avant. Nil : première séance qui atteint cette distance ou cette durée.
        public let previous: RunningEffort?
        public var id: String { effort.id }
    }

    public let impact: Impact?
    public let similar: Similar?
    public let passage: Passage?
    public let heartPace: HeartPace?
    /// Écart entre la forme montrée par cette sortie et le niveau des 42 jours précédents, en %.
    public let condition: Double?
    public let achievements: [Achievement]
    /// Mètres jamais courus auparavant. Nil sans tracé ou sans historique de tracés.
    public let newRoad: Double?
    public let critical: PhysiologyProfile.Critical?
    /// Lecture de la séance et conseils, du plus utile au moins utile.
    public let advice: [Insight]

    public var isEmpty: Bool {
        impact == nil && similar == nil && passage == nil && heartPace == nil && achievements.isEmpty && newRoad == nil && advice.isEmpty
    }

    public init(_ digest: SessionDigest, history: [SessionDigest], settings: AppSettings, calendar: Calendar = .current) {
        let past = history.filter { $0.id != digest.id && $0.start < digest.start }.sorted { $0.start > $1.start }
        let everything = past + [digest]
        let profile = PhysiologyProfile(everything, settings: settings, now: digest.end)
        critical = profile.criticalSpeed
        let load = TrainingLoad(everything, settings: settings, thresholdHeart: profile.thresholdHeart, now: digest.end, calendar: calendar)

        // Impact.
        if let own = load.loads[digest.id] {
            let day = load.days.firstIndex { $0.date == calendar.startOfDay(for: digest.start) }
            let fitness = day.flatMap { $0 > TrainingLoad.warmupDays ? load.days[$0 - 1].fitness : nil }
            impact = Impact(load: own.value, isEstimated: own.isEstimated, fitness: fitness.flatMap { $0 > 1 ? $0 : nil }, recoveryHours: load.recoveryHours,
                            intensity: TrainingLoad.intensity([digest], settings: settings, thresholdHeart: profile.thresholdHeart))
        } else { impact = nil }

        // Séances semblables.
        func pace(_ item: SessionDigest) -> Double? { item.adjustedPace ?? item.pace }
        func isClose(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.15 * b }
        let same = past.filter { digest.isRun ? $0.isRun : $0.activity == digest.activity }
        let recent = same.filter { item in
            digest.start.timeIntervalSince(item.start) <= 180 * 86_400
                && (item.setting == .indoor) == (digest.setting == .indoor)
                && (item.repetitions.count >= 3) == (digest.repetitions.count >= 3)
                && (digest.meters > 0 ? isClose(item.meters, digest.meters) : isClose(item.activeSeconds, digest.activeSeconds))
        }
        if recent.count >= 3 {
            let paces = recent.compactMap(pace), hearts = recent.filter(\.hasReliableHeart).compactMap(\.meanHeart)
            let own = pace(digest)
            similar = Similar(sessions: recent.map(\.id),
                              pace: own.flatMap { own in paces.count >= 3 ? RunningMath.median(paces).map { own - $0 } : nil },
                              heart: digest.hasReliableHeart && hearts.count >= 3 ? digest.meanHeart.flatMap { own in RunningMath.median(hearts).map { own - $0 } } : nil,
                              rank: own.map { own in 1 + paces.filter { $0 < own }.count })
        } else { similar = nil }

        // Parcours habituel.
        if digest.isRun, let signature = RouteMatcher.Signature(digest), let own = digest.pace {
            let others = same.filter { $0.pace != nil && RouteMatcher.Signature($0)?.matches(signature) == true }
            if let previous = others.first, let last = previous.pace,
               let best = others.min(by: { ($0.pace ?? .infinity) < ($1.pace ?? .infinity) }), let top = best.pace {
                passage = Passage(rank: 1 + others.filter { ($0.pace ?? .infinity) < own }.count, count: others.count + 1, toBest: own - top,
                                  toPrevious: own - last, previousDate: previous.start, best: best.id)
            } else { passage = nil }
        } else { passage = nil }

        // Allure à la fréquence cardiaque la plus courue de la séance.
        if digest.isRun, let band = digest.pulseBands.filter({ $0.seconds >= 300 }).max(by: { $0.seconds < $1.seconds }),
           let own = digest.speed(atHeart: Double(band.bpm) + 2.5), own > 0 {
            let bpm = Double(band.bpm) + 2.5
            let usual = same.filter { digest.start.timeIntervalSince($0.start) <= 42 * 86_400 }.compactMap { $0.speed(atHeart: bpm) }.filter { $0 > 0 }
            heartPace = usual.count >= 3 ? RunningMath.median(usual).map { HeartPace(bpm: bpm, gap: 1000 / own - 1000 / $0, runs: usual.count) } : nil
        } else { heartPace = nil }

        if let own = PulseFitness(digest, resting: Double(settings.restingHeartRateBpm), maximum: Double(settings.maxHeartRateBpm)),
           let level = AerobicTrend(same, settings: settings).level(at: digest.start) {
            condition = 100 * (own.value / level.value - 1)
        } else { condition = nil }

        // Records à la date de la séance.
        var known: [RunningEffort.Target: [RunningEffort]] = [:]
        for item in same where item.isRun { for effort in item.efforts { known[effort.target, default: []].append(effort) } }
        achievements = digest.efforts.compactMap { effort -> Achievement? in
            let others = known[effort.target] ?? []
            let rank = 1 + others.filter { $0.score > effort.score }.count
            guard rank <= 3, !same.isEmpty, rank == 1 || others.count >= 5 else { return nil }
            return Achievement(effort: effort, rank: rank, previous: others.max { $0.score < $1.score })
        }.sorted { ($0.rank, -$0.effort.meters) < ($1.rank, -$1.effort.meters) }

        // Routes nouvelles.
        let tracks = past.reversed().compactMap(\.track)
        if let track = digest.track, tracks.count >= 3 {
            var coverage = RoadCoverage()
            for item in tracks { _ = coverage.add(item) }
            newRoad = coverage.add(track).new
        } else { newRoad = nil }

        advice = Self.advice(digest, impact: impact, profile: profile, settings: settings)
    }

    // MARK: - Lecture et conseils

    private static func advice(_ digest: SessionDigest, impact: Impact?, profile: PhysiologyProfile, settings: AppSettings) -> [Insight] {
        var result: [Insight] = []
        func add(_ topic: Insight.Topic, _ tone: Insight.Tone, _ title: String, _ detail: String, _ evidence: [(String, String)], _ priority: Double) {
            result.append(Insight(topic: topic, tone: tone, title: title, detail: detail, evidence: evidence.map { .init(label: $0.0, value: $0.1) },
                                  caveat: nil, sessions: [digest.id], priority: priority))
        }
        func pace(_ value: Double) -> String { Formatters.pace_string(sec_per_km: value, unitSystem: settings.unitSystem) }
        func percent(_ value: Double) -> String { Formatters.number_string(value, decimals: 0) + tr(" %") }
        let isRepeated = digest.repetitions.count >= 3
        let isRace = digest.intent == .race

        // Départ trop rapide ou accélération finale, hors fractionné. Seuil au-dessus du bruit GPS.
        if digest.isRun, !isRepeated, digest.meters >= 5_000, let first = digest.firstHalfSeconds, let second = digest.secondHalfSeconds, first > 0, second > 0 {
            let change = 100 * (second / first - 1)
            let half = digest.meters / 2000
            let evidence = [(tr("Première moitié"), pace(first / half)), (tr("Deuxième moitié"), pace(second / half))]
            if change >= 3 {
                add(.intervals, .caution, tr("Deuxième moitié plus lente de \(percent(change))"),
                    isRace ? tr("Un départ à \(pace((first + second) / 2 / half)) aurait réparti le même temps sur toute la course.") : tr("Partir plus lentement aiderait à tenir l’allure jusqu’au bout."), evidence, 80)
            } else if change <= -2 {
                add(.intervals, .progress, tr("Fini plus vite que commencé"), tr("La deuxième moitié est plus rapide de \(percent(-change))."), evidence, 40)
            }
        }

        // Dernières répétitions.
        if isRepeated {
            let speeds = digest.repetitions.map { $0.meters / max(1, $0.seconds) }
            let quarter = max(1, speeds.count / 4), half = max(1, speeds.count / 2)
            let start = speeds.prefix(half).reduce(0, +) / Double(half), end = speeds.suffix(quarter).reduce(0, +) / Double(quarter)
            if start > 0, end > 0 {
                let loss = 100 * (start / end - 1)
                let evidence = [(tr("Première moitié"), pace(1000 / start)), (tr("Dernier quart"), pace(1000 / end))]
                if loss >= 2 {
                    add(.intervals, .caution, tr("Dernières répétitions plus lentes de \(percent(loss))"),
                        tr("Commencer autour de \(pace(1000 / (speeds.reduce(0, +) / Double(speeds.count)))) permettrait de toutes les tenir."), evidence, 85)
                } else {
                    add(.intervals, .progress, tr("Répétitions tenues jusqu’au bout"), tr("Le dernier quart est à moins de 2 % de la première moitié."), evidence, 45)
                }
            }
        }

        // Sortie longue sans fractionné, courue entre les deux seuils.
        if digest.isRun, !isRepeated, !isRace, digest.intent != .threshold, digest.intent != .intervals, digest.activeSeconds >= 2_400, digest.hasReliableHeart, let impact, let threshold = profile.thresholdHeart {
            let seconds = impact.intensity.seconds, total = impact.intensity.totalSeconds
            if total > 0, seconds[1] / total >= 0.5, seconds[2] / total < 0.2 {
                let limit = 0.89 * threshold
                let easy = digest.speed(atHeart: limit - 3).flatMap { $0 > 0 ? tr(" Aujourd’hui, cela correspondait à \(pace(1000 / $0)) sur le plat.") : nil } ?? ""
                add(.intensity, .neutral, tr("\(percent(100 * seconds[1] / total)) du temps en intensité modérée"),
                    tr("Pour une sortie d’endurance, reste sous \(Int(limit.rounded())) bpm.\(easy)"), [(tr("Premier seuil estimé"), "\(Int(limit.rounded())) bpm")], 60)
            }
        }

        // Dérive.
        if digest.activeSeconds >= 3_600, !isRepeated, let drift = digest.decoupling, digest.hasReliableHeart {
            if drift >= 5 {
                let heat = (digest.temperature ?? 0) >= 22
                add(.drift, .caution, tr("L’efficacité baisse de \(percent(drift)) en deuxième moitié"),
                    heat ? tr("La chaleur (\(Int((digest.temperature ?? 0).rounded())) °C) explique une partie de l’écart.") : tr("Des sorties longues à allure stable font reculer ce moment."),
                    [(tr("Découplage"), Formatters.number_string(drift, decimals: 1) + tr(" %"))], 65)
            } else if drift < 3 {
                add(.drift, .progress, tr("Endurance solide"), tr("Moins de 3 % d’efficacité perdue entre les deux moitiés."), [(tr("Découplage"), Formatters.number_string(drift, decimals: 1) + tr(" %"))], 35)
            }
        }

        // Suite à donner.
        if let hours = impact?.recoveryHours, hours >= 18 {
            add(.recovery, .neutral, hours >= 36 ? tr("Garde deux jours faciles") : tr("Garde un jour facile"),
                tr("Ta fatigue modélisée met environ \(Int(hours.rounded())) h à revenir à ton niveau habituel. Tes sensations priment."),
                [(tr("Récupération estimée"), tr("\(Int(hours.rounded())) h"))], 70)
        }
        return result.sorted { $0.priority > $1.priority }
    }
}
