import Foundation

/// Analyse de la nuit suivant une séance et comparaison au niveau habituel.
///
/// Règles documentées :
/// - La « nuit suivante » n'est PAS la première période de sommeil de la journée :
///   les épisodes candidats sont ceux qui chevauchent [fin de séance − 2 h, fin + 36 h],
///   et la première nuit démarrant après la fin de la séance est retenue (voir `select_night`).
/// - Les échantillons de FC hors de l'épisode ne comptent pas ; les horodatages
///   dupliqués sont dédupliqués. La moyenne pondérée par le temps est proposée en
///   complément quand l'échantillonnage est irrégulier.
/// - La HRV est présentée avec SON type de mesure (SDNN ici) : jamais convertie
///   artificiellement en RMSSD.
/// - Ces valeurs sont des TENDANCES, pas un diagnostic de récupération : stress,
///   alcool, maladie, chaleur et autres facteurs influencent ces mesures.
public enum SleepRecoveryMath {

    public static let formulaVersion = 5

    /// Fenêtre de recherche de la nuit : de fin de séance − 2 h à fin + 36 h.
    public static let searchWindowStartOffset: TimeInterval = -2 * 3600
    public static let searchWindowEndOffset: TimeInterval = 36 * 3600
    /// Fenêtre de recherche de la nuit PRÉCÉDENTE (IW-UI-01-C02) :
    /// de début de séance − 36 h à début + 2 h.
    public static let previousWindowStartOffset: TimeInterval = -36 * 3600
    public static let previousWindowEndOffset: TimeInterval = 2 * 3600
    /// Durée minimale d'un épisode pour être considéré comme une nuit significative.
    public static let minEpisodeSeconds: TimeInterval = 3 * 3600
    /// Plafond d'intervalle pondéré pour la moyenne temporelle de FC (secondes).
    public static let maxWeightedGapSeconds: TimeInterval = 10 * 60

    /// Segment brut de sommeil tel que fourni par HealthKit (un stade sur une plage).
    public struct SleepSegment: Codable, Hashable, Sendable {
        public let start: Date
        public let end: Date
        /// Nom du stade (« profond », « paradoxal », « essentiel », « éveillé », …).
        public let stageName: String
        /// Source des données (nom de l'app qui a enregistré).
        public let sourceName: String

        public init(start: Date, end: Date, stageName: String, sourceName: String) {
            self.start = start
            self.end = end
            self.stageName = stageName
            self.sourceName = sourceName
        }
    }

    /// Tolérance de continuité entre deux segments d'une même nuit (secondes). Un lever ou une montre
    /// retirée un moment laisse un trou dans les mesures : à une minute, il coupait la nuit en deux et
    /// seule la plus longue moitié était comptée. Le trou lui-même n'est jamais compté comme du sommeil.
    public static let segmentMergeToleranceSeconds: TimeInterval = 45 * 60
    /// Se lever puis se recoucher reste la même nuit, comme dans Santé : une vraie nuit de sommeil peut
    /// reprendre jusqu'à trois heures plus tard, un premier somme plus court moins de deux heures après.
    /// Au-delà, c'est une sieste ou une autre nuit.
    static let resumedNightSeconds: TimeInterval = 3 * 3600
    static let resumedNapSeconds: TimeInterval = 2 * 3600
    /// Deux sommeils séparés de moins de deux heures sont reliés par un éveil à l'affichage.
    static let bridgedSeconds: TimeInterval = 2 * 3600

    /// Stades comptés comme du sommeil.
    static let asleepStages = ["essentiel", "profond", "paradoxal", "non spécifié"]

    /// Partition des mesures en intervalles disjoints. « Au lit » ne prouve
    /// pas le sommeil. Les stades détaillés priment sur le sommeil générique ;
    /// quand deux sources se contredisent, celle qui a mesuré le plus de phases fait foi
    /// pour toute la période. À égalité, le stade reste non spécifié (ou indéterminé si
    /// éveil et sommeil se contredisent). Aucune durée comptée deux fois.
    static func normalized_segments(_ segments: [SleepSegment]) -> [SleepSegment] {
        let known = Set(["éveillé", "essentiel", "profond", "paradoxal", "non spécifié", "indéterminé"])
        let valid = segments.filter {
            $0.start.timeIntervalSinceReferenceDate.isFinite &&
            $0.end.timeIntervalSinceReferenceDate.isFinite &&
            $0.end > $0.start && known.contains($0.stageName)
        }
        var phaseSeconds: [String: TimeInterval] = [:]
        for segment in valid where ["essentiel", "profond", "paradoxal"].contains(segment.stageName) {
            phaseSeconds[segment.sourceName, default: 0] += segment.end.timeIntervalSince(segment.start)
        }
        let ranking = phaseSeconds.sorted { $0.value > $1.value }
        let reference = ranking.count == 1 || (ranking.count > 1 && ranking[0].value > ranking[1].value) ? ranking[0].key : nil
        let starts = Dictionary(grouping: valid.indices, by: { valid[$0].start })
        let ends = Dictionary(grouping: valid.indices, by: { valid[$0].end })
        let boundaries = Set(starts.keys).union(ends.keys).sorted()
        var active: Set<Int> = []
        var result: [SleepSegment] = []
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            for index in ends[start] ?? [] { active.remove(index) }
            for index in starts[start] ?? [] { active.insert(index) }
            let candidates = active.map { valid[$0] }
            let detailed = candidates.filter { $0.stageName != "non spécifié" && $0.stageName != "indéterminé" }
            var preferred = detailed.isEmpty ? candidates : detailed
            if Set(preferred.map(\.stageName)).count > 1 {
                let trusted = preferred.filter { $0.sourceName == reference }
                if !trusted.isEmpty { preferred = trusted }
            }
            let stages = Set(preferred.map(\.stageName))
            guard !stages.isEmpty else { continue }
            let stage: String
            if stages.count == 1, let single = stages.first {
                stage = single
            } else if stages.contains("éveillé") || stages.contains("indéterminé") {
                stage = "indéterminé"
            } else {
                stage = "non spécifié"
            }
            let sources = Set(preferred.map(\.sourceName))
            let source = sources.count == 1 ? (sources.first ?? "") : "Sources multiples"
            if let last = result.last, last.end == start, last.stageName == stage, last.sourceName == source {
                result[result.count - 1] = SleepSegment(start: last.start, end: end, stageName: stage, sourceName: source)
            } else {
                result.append(SleepSegment(start: start, end: end, stageName: stage, sourceName: source))
            }
        }
        return result
    }

    /// Une nuit regroupe des intervalles normalisés consécutifs ; les trous,
    /// même tolérés pour le regroupement, ne comptent pas comme sommeil. Un trou trop long pour
    /// une mesure manquante est un lever : il est gardé à part et ne fait plus partie de la nuit.
    public static func episodes_from_segments(_ segments: [SleepSegment]) -> [Episode] {
        var result: [Episode] = []
        var currentStart: Date?
        var currentEnd: Date?
        var currentStages: [String: TimeInterval] = [:]
        var currentSources: Set<String> = []
        var currentBreaks: [DateInterval] = []
        func flush() {
            if let currentStart, let currentEnd {
                let source = currentSources.count == 1 ? (currentSources.first ?? "") : "Sources multiples"
                let episode = Episode(start: currentStart, end: currentEnd, stageSeconds: currentStages, sourceName: source, breaks: currentBreaks)
                if episode.totalSleepSeconds > 0 { result.append(episode) }
            }
            currentStart = nil
            currentEnd = nil
            currentStages = [:]
            currentSources = []
            currentBreaks = []
        }
        for segment in normalized_segments(segments) {
            if let previousEnd = currentEnd {
                let gap = segment.start.timeIntervalSince(previousEnd)
                let slept = asleepStages.reduce(0) { $0 + (currentStages[$1] ?? 0) }
                if gap >= (slept >= minEpisodeSeconds ? resumedNightSeconds : resumedNapSeconds) {
                    flush()
                } else if gap > segmentMergeToleranceSeconds {
                    currentBreaks.append(DateInterval(start: previousEnd, end: segment.start))
                }
            }
            if currentStart == nil { currentStart = segment.start }
            currentEnd = segment.end
            currentStages[segment.stageName, default: 0] += segment.end.timeIntervalSince(segment.start)
            currentSources.insert(segment.sourceName)
        }
        flush()
        return result
    }

    /// Épisode de sommeil (stades en secondes).
    public struct Episode: Codable, Hashable, Sendable {
        public let start: Date
        public let end: Date
        /// Secondes par stade, clé = nom du stade (« profond », « paradoxal », « essentiel », « éveillé »).
        public let stageSeconds: [String: TimeInterval]
        /// Source des données (ex. « Apple Watch », nom de l'app Santé).
        public let sourceName: String
        /// Levers de plus de 45 minutes entre deux sommeils de la même nuit ; nil s'il n'y en a pas.
        public let breaks: [DateInterval]?

        /// Du début à la fin, sans le temps passé levé.
        public var duration: TimeInterval {
            max(0, end.timeIntervalSince(start) - (breaks ?? []).reduce(0) { $0 + $1.duration })
        }

        /// Périodes de la nuit, de part et d'autre des levers.
        public var parts: [DateInterval] {
            guard let breaks, !breaks.isEmpty, end >= start else { return end >= start ? [DateInterval(start: start, end: end)] : [] }
            return zip([start] + breaks.map(\.end), breaks.map(\.start) + [end]).map { DateInterval(start: $0, end: max($0, $1)) }
        }

        /// Vrai pendant la nuit, faux pendant un lever : le cœur debout n'est pas celui du sommeil.
        public func contains(_ date: Date) -> Bool {
            date >= start && date <= end && !(breaks ?? []).contains { $0.start < date && date < $0.end }
        }

        /// Durée effectivement classée comme sommeil, distincte du temps au lit.
        public var totalSleepSeconds: TimeInterval {
            if stageSeconds.isEmpty { return duration } // anciens épisodes sans détail
            return min(duration, asleepStages.reduce(0) {
                $0 + max(0, stageSeconds[$1] ?? 0)
            })
        }

        public init(start: Date, end: Date, stageSeconds: [String: TimeInterval], sourceName: String, breaks: [DateInterval] = []) {
            self.start = start
            self.end = end
            self.stageSeconds = stageSeconds
            self.sourceName = sourceName
            self.breaks = breaks.isEmpty ? nil : breaks
        }
    }

    /// Résumé de la nuit associée à une séance.
    public struct NightReport: Codable, Hashable, Sendable {
        public let episodeStart: Date
        public let episodeEnd: Date
        public let totalSleepSeconds: TimeInterval
        public let deepSleepSeconds: Double?
        public let remSleepSeconds: Double?
        public let coreSleepSeconds: Double?
        public let awakeSeconds: Double?
        public let nightHeartRateAverageBpm: Double?
        public let nightHeartRateMinimumBpm: Double?
        public let nightHeartRateMaximumBpm: Double?
        /// Moyenne de FC pondérée par le temps (complément si échantillonnage irrégulier).
        public let nightHeartRateTimeWeightedBpm: Double?
        /// HRV SDNN moyenne nocturne en ms (nil si aucune mesure SDNN).
        public let hrvSdnnMsAverage: Double?
        public let hrvSampleCount: Int
        public let respiratoryRateAverage: Double?
        public let spo2AveragePercent: Double?
        public let spo2MinPercent: Double?
        public let heartRateSampleCount: Int
        public let sourceName: String
        public let trace: MetricTrace

        public init(
            episodeStart: Date,
            episodeEnd: Date,
            totalSleepSeconds: TimeInterval,
            deepSleepSeconds: Double?,
            remSleepSeconds: Double?,
            coreSleepSeconds: Double?,
            awakeSeconds: Double?,
            nightHeartRateAverageBpm: Double?,
            nightHeartRateMinimumBpm: Double?,
            nightHeartRateMaximumBpm: Double?,
            nightHeartRateTimeWeightedBpm: Double?,
            hrvSdnnMsAverage: Double?,
            hrvSampleCount: Int,
            respiratoryRateAverage: Double?,
            spo2AveragePercent: Double?,
            spo2MinPercent: Double?,
            heartRateSampleCount: Int,
            sourceName: String,
            trace: MetricTrace
        ) {
            self.episodeStart = episodeStart
            self.episodeEnd = episodeEnd
            self.totalSleepSeconds = totalSleepSeconds
            self.deepSleepSeconds = deepSleepSeconds
            self.remSleepSeconds = remSleepSeconds
            self.coreSleepSeconds = coreSleepSeconds
            self.awakeSeconds = awakeSeconds
            self.nightHeartRateAverageBpm = nightHeartRateAverageBpm
            self.nightHeartRateMinimumBpm = nightHeartRateMinimumBpm
            self.nightHeartRateMaximumBpm = nightHeartRateMaximumBpm
            self.nightHeartRateTimeWeightedBpm = nightHeartRateTimeWeightedBpm
            self.hrvSdnnMsAverage = hrvSdnnMsAverage
            self.hrvSampleCount = hrvSampleCount
            self.respiratoryRateAverage = respiratoryRateAverage
            self.spo2AveragePercent = spo2AveragePercent
            self.spo2MinPercent = spo2MinPercent
            self.heartRateSampleCount = heartRateSampleCount
            self.sourceName = sourceName
            self.trace = trace
        }
    }

    /// Écart maximal entre une sieste longue et la nuit qui la suit, pour préférer la nuit.
    static let sameNightSpanSeconds: TimeInterval = 12 * 3600

    /// Sélectionne l'épisode « nuit suivante » et liste les autres nuits consultables. La fenêtre de
    /// 36 h peut contenir deux nuits : c'est la première qui suit la séance, même plus courte.
    public static func select_night(session_end sessionEnd: Date, episodes: [Episode]) -> (selected: Episode?, others: [Episode]) {
        let windowStart = sessionEnd.addingTimeInterval(searchWindowStartOffset)
        let windowEnd = sessionEnd.addingTimeInterval(searchWindowEndOffset)
        var candidates: [Episode] = []
        for episode in episodes {
            // Un candidat chevauche la fenêtre de recherche et a une durée significative.
            if episode.end >= windowStart && episode.start <= windowEnd && episode.totalSleepSeconds >= minEpisodeSeconds {
                candidates.append(episode)
            }
        }
        var selected: Episode?
        // Priorité : la première nuit APRÈS la séance, soit l'épisode le plus long parmi ceux qui
        // commencent dans les 12 h du premier (une sieste de l'après-midi ne remplace pas la nuit).
        let afterSession = candidates.filter { $0.start >= sessionEnd }
        if let first = afterSession.map(\.start).min() {
            selected = afterSession.filter { $0.start.timeIntervalSince(first) < sameNightSpanSeconds }.max { $0.duration < $1.duration }
        } else {
            // Sinon : le plus long chevauchant la fenêtre (séance tardive, endormissement proche).
            selected = candidates.max { $0.duration < $1.duration }
        }
        var others: [Episode] = []
        if let selected {
            for episode in candidates {
                if episode.start != selected.start || episode.end != selected.end {
                    others.append(episode)
                }
            }
            others.sort { $0.start < $1.start }
        } else {
            others = candidates.sorted { $0.start < $1.start }
        }
        return (selected, others)
    }

    /// Sélectionne la nuit PRÉCÉDENTE à une séance (IW-UI-01-C02) : les candidats
    /// chevauchent [début − 36 h, début + 2 h] ; seul l'épisode significatif
    /// le plus récent FINISSANT avant le début de la séance est retenu.
    public static func select_previous_night(session_start sessionStart: Date, episodes: [Episode]) -> Episode? {
        var result: Episode?
        let windowStart = sessionStart.addingTimeInterval(previousWindowStartOffset)
        let windowEnd = sessionStart.addingTimeInterval(previousWindowEndOffset)
        var candidates: [Episode] = []
        for episode in episodes {
            if episode.end >= windowStart && episode.start <= windowEnd && episode.totalSleepSeconds >= minEpisodeSeconds {
                candidates.append(episode)
            }
        }
        if !candidates.isEmpty {
            let beforeSession = candidates.filter { $0.end <= sessionStart }
            if !beforeSession.isEmpty {
                result = beforeSession.max { $0.end < $1.end }
            }
        }
        return result
    }

    /// Segments bruts chevauchant l'épisode, rognés à ses bornes (hypnogramme :
    /// vrais intervalles, aucun stade inventé pour les trous).
    public static func segments_in_episode(_ segments: [SleepSegment], episode: Episode) -> [SleepSegment] {
        var result: [SleepSegment] = []
        for segment in segments {
            let clippedStart = max(segment.start, episode.start)
            let clippedEnd = min(segment.end, episode.end)
            if clippedEnd > clippedStart {
                result.append(SleepSegment(
                    start: clippedStart,
                    end: clippedEnd,
                    stageName: segment.stageName,
                    sourceName: segment.sourceName
                ))
            }
        }
        return normalized_segments(result)
    }

    /// Nuit sans trou, pour l'affichage : le temps non mesuré entre deux sommeils séparés de moins de
    /// deux heures devient un éveil, réuni aux éveils voisins. Le temps de sommeil ne change pas.
    public static func bridged(_ segments: [SleepSegment]) -> [SleepSegment] {
        // Éveil et sommeil contradictoires : rien ne prouve le sommeil, ce temps est traité comme un trou.
        let parts = normalized_segments(segments).filter { $0.stageName != "indéterminé" }
        var result: [SleepSegment] = []
        var lastSleep: Date?
        /// Éveils et trous depuis le dernier sommeil, gardés tant que la suite n'est pas connue.
        var pending: [SleepSegment] = []
        for part in parts {
            guard asleepStages.contains(part.stageName) else { pending.append(part); continue }
            if let lastSleep, part.start > lastSleep, part.start.timeIntervalSince(lastSleep) < bridgedSeconds {
                result.append(SleepSegment(start: lastSleep, end: part.start, stageName: "éveillé", sourceName: pending.first?.sourceName ?? part.sourceName))
            } else { result += pending }
            pending = []
            result.append(part)
            lastSleep = part.end
        }
        return result + pending
    }

    /// Réveils d'une nuit : nombre d'intervalles « éveillé » et durée cumulée
    /// (sur segments déjà rognés à l'épisode).
    public static func wake_statistics(segments: [SleepSegment]) -> (count: Int, totalSeconds: Double) {
        var count = 0
        var totalSeconds: Double = 0
        var lastWakeEnd: Date?
        for segment in normalized_segments(segments) where segment.stageName == "éveillé" {
            if lastWakeEnd != segment.start { count += 1 }
            totalSeconds += segment.end.timeIntervalSince(segment.start)
            lastWakeEnd = segment.end
        }
        return (count, totalSeconds)
    }

    /// Construit le résumé de la nuit depuis les échantillons tombant dans l'épisode.
    public static func night_report(
        episode: Episode,
        heartRateSamples: [MetricSample],
        hrvSdnnSamples: [MetricSample],
        respiratoryRateSamples: [MetricSample],
        spo2Samples: [MetricSample]
    ) -> NightReport {
        let hr = in_episode(heartRateSamples, episode: episode)
        let hrv = in_episode(hrvSdnnSamples, episode: episode)
        let resp = in_episode(respiratoryRateSamples, episode: episode)
        let spo2 = in_episode(spo2Samples, episode: episode)
        let hrValues = hr.map(\.value)
        var hrAverage: Double?
        if !hrValues.isEmpty {
            hrAverage = RunningMath.mean(hrValues)
        }
        let hrWeighted = time_weighted_average(hr)
        let hrvValues = hrv.map(\.value)
        var hrvAverage: Double?
        if !hrvValues.isEmpty {
            hrvAverage = RunningMath.mean(hrvValues)
        }
        let respValues = resp.map(\.value)
        var respAverage: Double?
        if !respValues.isEmpty {
            respAverage = RunningMath.mean(respValues)
        }
        let spo2Values = spo2.map(\.value)
        var spo2Average: Double?
        if !spo2Values.isEmpty {
            spo2Average = RunningMath.mean(spo2Values)
        }
        let reliability: MetricReliability
        if hrValues.count >= 30 {
            reliability = .high
        } else if hrValues.count > 0 {
            reliability = .medium
        } else {
            reliability = .low
        }
        let trace = MetricTrace(
            source: .healthKit,
            reliability: reliability,
            sampleCount: hrValues.count,
            coveredSeconds: episode.duration,
            formulaVersion: Self.formulaVersion,
            limitations: "Échantillons ponctuels HealthKit ; tendances, pas un diagnostic."
        )
        return NightReport(
            episodeStart: episode.start,
            episodeEnd: episode.end,
            totalSleepSeconds: episode.totalSleepSeconds,
            deepSleepSeconds: episode.stageSeconds["profond"],
            remSleepSeconds: episode.stageSeconds["paradoxal"],
            coreSleepSeconds: episode.stageSeconds["essentiel"],
            awakeSeconds: episode.stageSeconds["éveillé"],
            nightHeartRateAverageBpm: hrAverage,
            nightHeartRateMinimumBpm: hrValues.min(),
            nightHeartRateMaximumBpm: hrValues.max(),
            nightHeartRateTimeWeightedBpm: hrWeighted,
            hrvSdnnMsAverage: hrvAverage,
            hrvSampleCount: hrvValues.count,
            respiratoryRateAverage: respAverage,
            spo2AveragePercent: spo2Average,
            spo2MinPercent: spo2Values.min(),
            heartRateSampleCount: hrValues.count,
            sourceName: episode.sourceName,
            trace: trace
        )
    }

    /// Écart relatif à une base habituelle, en % : (courant − base) / base × 100.
    /// nil si la base est absente ou nulle.
    public static func relative_deviation_percent(current: Double, baseline: Double?) -> Double? {
        var result: Double?
        if let baseline, baseline > 0 {
            result = (current - baseline) / baseline * 100.0
        }
        return result
    }

    /// Nombre minimal de nuits valides avant de publier une baseline (moins → nil, rien n'est inventé).
    public static let baselineMinNights7Days = 3
    public static let baselineMinNights28Days = 10

    /// FC moyenne d'une nuit (moyenne des échantillons tombant dans l'épisode, nil si aucun).
    public static func night_heart_rate_average(episode: Episode, heartRateSamples: [MetricSample]) -> Double? {
        let values = in_episode(heartRateSamples, episode: episode).map(\.value)
        var result: Double?
        if !values.isEmpty {
            result = RunningMath.mean(values)
        }
        return result
    }

    /// HRV SDNN moyenne d'une nuit (nil si aucune mesure dans l'épisode).
    public static func night_hrv_average(episode: Episode, hrvSdnnSamples: [MetricSample]) -> Double? {
        let values = in_episode(hrvSdnnSamples, episode: episode).map(\.value)
        var result: Double?
        if !values.isEmpty {
            result = RunningMath.mean(values)
        }
        return result
    }

    /// Baselines habituelles : moyenne des moyennes nocturnes des nuits dont le DÉBUT
    /// tombe dans [référence − N jours, référence]. Les nuits trop courtes (< minEpisodeSeconds)
    /// sont ignorées. Nil par grandeur si moins de `minNights` nuits valides.
    public static func baseline_night_average(
        episodes: [Episode],
        heartRateSamples: [MetricSample],
        hrvSdnnSamples: [MetricSample],
        referenceDate: Date,
        days: Int,
        minNights: Int
    ) -> (heartRateBpm: Double?, hrvMs: Double?) {
        let windowStart = referenceDate.addingTimeInterval(TimeInterval(-days * 24 * 3600))
        var hrNightValues: [Double] = []
        var hrvNightValues: [Double] = []
        for episode in episodes {
            // Une nuit compte si elle commence avant la référence et après le début de fenêtre.
            if episode.start >= windowStart && episode.end <= referenceDate && episode.totalSleepSeconds >= minEpisodeSeconds {
                if let hr = night_heart_rate_average(episode: episode, heartRateSamples: heartRateSamples) {
                    hrNightValues.append(hr)
                }
                if let hrv = night_hrv_average(episode: episode, hrvSdnnSamples: hrvSdnnSamples) {
                    hrvNightValues.append(hrv)
                }
            }
        }
        var hrResult: Double?
        if hrNightValues.count >= minNights {
            hrResult = RunningMath.mean(hrNightValues)
        }
        var hrvResult: Double?
        if hrvNightValues.count >= minNights {
            hrvResult = RunningMath.mean(hrvNightValues)
        }
        return (hrResult, hrvResult)
    }

    // MARK: - Helpers

    /// Échantillons dont l'horodatage tombe dans l'épisode, triés, horodatages dupliqués retirés.
    private static func in_episode(_ samples: [MetricSample], episode: Episode) -> [MetricSample] {
        var result: [MetricSample] = []
        // Filtrer avant de trier : la même série de 28 jours est relue pour chaque nuit.
        let sorted = samples.filter { episode.contains($0.timestamp) }.sorted { $0.timestamp < $1.timestamp }
        var previousTimestamp: Date?
        for sample in sorted {
            if sample.value.isFinite && sample.value > 0 {
                if let previousTimestamp {
                    // Un même horodatage ne compte qu'une fois (le dernier, le plus récent).
                    if sample.timestamp == previousTimestamp {
                        result[result.count - 1] = sample
                    } else {
                        result.append(sample)
                    }
                } else {
                    result.append(sample)
                }
                previousTimestamp = sample.timestamp
            }
        }
        return result
    }

    /// Moyenne pondérée par le temps : chaque valeur pèse jusqu'à l'échantillon suivant
    /// (plafonné à `maxWeightedGapSeconds` pour éviter les trous de mesure).
    private static func time_weighted_average(_ samples: [MetricSample]) -> Double? {
        var result: Double?
        let count = samples.count
        if count >= 2 {
            var weightedSum = 0.0
            var totalWeight: TimeInterval = 0
            for index in 0..<(count - 1) {
                let gap = samples[index + 1].timestamp.timeIntervalSince(samples[index].timestamp)
                let weight = min(gap, maxWeightedGapSeconds)
                if weight > 0 {
                    weightedSum += samples[index].value * weight
                    totalWeight += weight
                }
            }
            if totalWeight > 0 {
                result = weightedSum / totalWeight
            }
        }
        return result
    }
}
