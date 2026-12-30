import Foundation

/// Constat tiré de l'historique, avec les chiffres qui le fondent.
public struct Insight: Identifiable, Hashable, Sendable {
    public enum Tone: Sendable { case progress, caution, neutral }
    public enum Topic: String, Sendable {
        case efficiency, drift, route, load, intervals, projection, records, stagnation, intensity, settings, heat, technique, recovery, sleep, climbing
    }
    public struct Evidence: Hashable, Sendable {
        public let label: String
        public let value: String
    }

    public let topic: Topic
    public let tone: Tone
    public let title: String
    public let detail: String
    public let evidence: [Evidence]
    /// Limite principale de la comparaison.
    public let caveat: String?
    public let sessions: [UUID]
    /// Ordre d'affichage : le plus utile d'abord.
    public let priority: Double
    public var id: String { topic.rawValue + title }

    public var symbol: String {
        switch topic {
        case .efficiency: "heart.text.square"
        case .drift: "waveform.path.ecg"
        case .route: "map"
        case .load: "scalemass"
        case .intervals: "repeat"
        case .projection: "flag.checkered"
        case .records: "trophy.fill"
        case .stagnation: "chart.line.flattrend.xyaxis"
        case .intensity: "chart.bar.fill"
        case .settings: "slider.horizontal.3"
        case .heat: "thermometer.sun"
        case .technique: "figure.run"
        case .recovery: "bed.double.fill"
        case .sleep: "moon.zzz.fill"
        case .climbing: "mountain.2.fill"
        }
    }
}

/// Règles vérifiables, chacune avec un effectif minimal et un seuil lié à la variabilité des
/// sorties. Une règle sans données suffisantes n'affiche rien : elle dit ce qui lui manque.
public struct ObservationEngine {
    public private(set) var found: [Insight] = []
    /// Comparaisons encore impossibles, et ce qu'il leur faut.
    public private(set) var pending: [String] = []

    private let now: Date
    private let runs: [SessionDigest]
    private let settings: AppSettings
    private let profile: PhysiologyProfile

    public init(_ digests: [SessionDigest], settings: AppSettings, profile: PhysiologyProfile, load: TrainingLoad, projections: [RaceProjection],
                routes: [UsualRoute], fitness: [AerobicTrend.Point], wellness: [WellnessDay] = [], now: Date) {
        self.now = now
        self.settings = settings
        self.profile = profile
        runs = digests.filter { $0.isRun && $0.end <= now }.sorted { $0.start > $1.start }
        efficiency()
        drift()
        usual(routes)
        weekly(load)
        repetitions()
        projection(projections)
        records()
        trend(fitness)
        intensity(load)
        heartSetting()
        heat()
        technique()
        climbing()
        rest(wellness, load: load)
        found.sort { $0.priority > $1.priority }
    }

    // MARK: - Outils

    private func age(_ digest: SessionDigest) -> Double { now.timeIntervalSince(digest.start) / 86_400 }
    private func between(_ days: ClosedRange<Double>) -> [SessionDigest] { runs.filter { days.contains(age($0)) } }
    private func day(_ date: Date) -> String { date.formatted(.dateTime.locale(.app).day().month(.wide)) }
    private func number(_ value: Double, _ decimals: Int = 0) -> String { Formatters.number_string(value, decimals: decimals) }
    private func signed(_ value: Double, _ decimals: Int = 0) -> String { (value > 0 ? "+" : value < 0 ? "−" : "") + number(abs(value), decimals) }
    private func pace(_ secondsPerKm: Double) -> String { Formatters.pace_string(sec_per_km: secondsPerKm, unitSystem: settings.unitSystem) }
    private func distance(_ meters: Double) -> String { Formatters.distance_string(meters: meters, unitSystem: settings.unitSystem) }
    private var paceUnit: String { settings.unitSystem == .imperial ? tr("au mile") : tr("au kilomètre") }
    private func paceGap(_ secondsPerKm: Double) -> Double { secondsPerKm * (settings.unitSystem == .imperial ? UnitConversion.kilometers_per_mile : 1) }

    private struct Sample {
        let mean: Double, variance: Double, count: Int
        init(_ values: [Double]) {
            count = values.count
            mean = values.reduce(0, +) / Double(max(1, values.count))
            let average = mean
            variance = values.count > 1 ? values.reduce(0) { $0 + pow($1 - average, 2) } / Double(values.count - 1) : 0
        }
        /// Erreur type de la différence entre deux moyennes.
        func error(_ other: Sample) -> Double { (variance / Double(max(1, count)) + other.variance / Double(max(1, other.count))).squareRoot() }
    }

    private mutating func add(_ topic: Insight.Topic, _ tone: Insight.Tone, _ title: String, _ detail: String, _ evidence: [(String, String)],
                              caveat: String? = nil, sessions: [UUID] = [], priority: Double) {
        found.append(Insight(topic: topic, tone: tone, title: title, detail: detail, evidence: evidence.map { .init(label: $0.0, value: $0.1) },
                                 caveat: caveat, sessions: sessions, priority: priority))
    }

    // MARK: - Allure à fréquence cardiaque identique

    private mutating func efficiency() {
        func usable(_ items: [SessionDigest]) -> [SessionDigest] { items.filter { $0.setting != .indoor && $0.hasReliableHeart && !$0.pulseBands.isEmpty } }
        let recent = usable(between(0...35)), past = usable(between(70...125))
        guard recent.count >= 3, past.count >= 3 else {
            pending.append(tr("Allure à fréquence cardiaque identique : 3 sorties dehors avec cardio sur les 5 dernières semaines, et 3 il y a trois mois (\(recent.count) et \(past.count) actuellement)."))
            return
        }
        // Fréquence de référence : le milieu des minutes courues récemment, dans la zone d'endurance.
        let rest = Double(settings.restingHeartRateBpm), range = Double(settings.maxHeartRateBpm) - rest
        var bands: [Int: Double] = [:]
        for item in recent { for band in item.pulseBands where (0.55...0.88).contains((Double(band.bpm) + 2.5 - rest) / max(1, range)) { bands[band.bpm, default: 0] += band.seconds } }
        let total = bands.values.reduce(0, +)
        guard total >= 2_400 else { return }
        var sum = 0.0, reference = 0.0
        for bpm in bands.keys.sorted() {
            sum += bands[bpm] ?? 0
            if sum >= total / 2 { reference = Double(bpm) + 2.5; break }
        }
        let new = recent.compactMap { $0.speed(atHeart: reference) }.map { 1000 / $0 }
        let old = past.compactMap { $0.speed(atHeart: reference) }.map { 1000 / $0 }
        guard new.count >= 3, old.count >= 3 else { return }
        let a = Sample(new), b = Sample(old), gap = b.mean - a.mean
        let warm = RunningMath.mean(recent.compactMap(\.temperature)), cool = RunningMath.mean(past.compactMap(\.temperature))
        let weather = warm.flatMap { x in cool.map { x - $0 } }
        let caveat = weather.map { abs($0) >= 5 ? tr("Il faisait \(number(abs($0))) °C de \($0 > 0 ? tr("plus") : tr("moins")) en moyenne sur la période récente, ce qui peut expliquer une partie de l’écart.") : nil } ?? nil
        let bpm = Int(reference.rounded())
        let evidence = [(tr("5 dernières semaines"), tr("\(pace(a.mean)) · \(a.count) sorties")), (tr("Il y a trois mois"), tr("\(pace(b.mean)) · \(b.count) sorties")), (tr("Relief"), tr("retiré du calcul"))]
        if abs(gap) >= 3, abs(gap) > 2 * a.error(b) {
            add(.efficiency, gap > 0 ? .progress : .caution,
                tr("À \(bpm) bpm, tu cours \(number(paceGap(abs(gap)))) secondes \(gap > 0 ? tr("plus vite") : tr("moins vite")) \(paceUnit) qu’il y a trois mois"),
                tr("L’écart dépasse les variations habituelles entre tes sorties."), evidence, caveat: caveat, priority: 90 + min(9, abs(gap)))
        } else {
            add(.efficiency, .neutral, tr("Ton allure à \(bpm) bpm est stable depuis trois mois"), tr("L’écart mesuré (\(signed(paceGap(-gap))) s) reste dans les variations habituelles entre tes sorties."),
                evidence, caveat: caveat, priority: 35)
        }
    }

    // MARK: - Dérive cardiaque

    private mutating func drift() {
        let steady = between(0...120).filter { $0.repetitions.count < 3 && ($0.driftCovered ?? 0) >= 4_200 }
        let onsets = steady.compactMap(\.driftOnset)
        if steady.count >= 3, onsets.count >= 3, onsets.count * 2 >= steady.count, let onset = RunningMath.median(onsets) {
            add(.drift, .neutral, tr("Ta fréquence cardiaque dérive après environ \(Int((onset / 300).rounded()) * 5) minutes"),
                tr("À partir de là, ton efficacité reste plus de 5 % sous celle de la première demi-heure."),
                [(tr("Sorties concernées"), tr("\(onsets.count) sur \(steady.count) de plus de 70 min")), (tr("Plus tôt"), time(onsets.min() ?? onset)), (tr("Plus tard"), time(onsets.max() ?? onset))],
                caveat: tr("Chaleur, hydratation et allure irrégulière avancent aussi cette dérive."), priority: 62)
        } else if steady.count >= 3, let longest = steady.compactMap(\.driftCovered).max(), onsets.isEmpty {
            add(.drift, .progress, tr("Pas de dérive cardiaque marquée jusqu’à \(time(longest))"), tr("Ton efficacité tient toute la sortie, à moins de 5 % de celle de la première demi-heure."),
                [(tr("Sorties analysées"), tr("\(steady.count) de plus de 70 min"))], priority: 48)
        } else if steady.count < 3 {
            pending.append(tr("Début de la dérive cardiaque : 3 sorties régulières de plus de 70 min en 4 mois (\(steady.count) actuellement)."))
        }
        // Évolution du découplage sur les sorties d'au moins une heure.
        func decoupling(_ days: ClosedRange<Double>) -> [Double] {
            between(days).filter { $0.activeSeconds >= 3_600 && $0.repetitions.count < 3 && $0.hasReliableHeart }.compactMap(\.decoupling)
        }
        let new = decoupling(0...42), old = decoupling(43...140)
        guard new.count >= 3, old.count >= 3 else { return }
        let a = Sample(new), b = Sample(old), gap = a.mean - b.mean
        guard abs(gap) >= 1.5, abs(gap) > 2 * a.error(b) else { return }
        add(.drift, gap < 0 ? .progress : .caution, gap < 0 ? tr("Tu tiens mieux l’effort sur les sorties d’une heure et plus") : tr("Ta fréquence cardiaque dérive davantage sur les sorties d’une heure et plus"),
            tr("Le découplage allure/fréquence cardiaque passe de \(number(b.mean, 1)) % à \(number(a.mean, 1)) %."),
            [(tr("6 dernières semaines"), tr("\(number(a.mean, 1)) % · \(a.count) sorties")), (tr("14 semaines d’avant"), tr("\(number(b.mean, 1)) % · \(b.count) sorties"))],
            caveat: tr("Le découplage dépend aussi de la chaleur et du profil du parcours."), priority: 66)
    }

    // MARK: - Parcours habituels

    private mutating func usual(_ routes: [UsualRoute]) {
        let candidates = routes.compactMap { route -> (UsualRoute, UsualRoute.Passage)? in
            guard let last = route.passages.first, now.timeIntervalSince(last.date) <= 21 * 86_400, route.passages.count >= 4 else { return nil }
            return (route, last)
        }
        guard let (route, last) = candidates.max(by: { $0.1.date < $1.1.date }) else {
            if routes.allSatisfy({ $0.passages.count < 4 }) { pending.append(tr("Comparaison sur un parcours habituel : 4 passages sur le même tracé, dans le même sens.")) }
            return
        }
        let before = Array(route.passages.dropFirst())
        let usualPace = RunningMath.median(before.map(\.pace)) ?? last.pace
        let gain = usualPace - last.pace
        let heartGap = last.meanHeart.flatMap { heart in RunningMath.median(before.compactMap(\.meanHeart)).map { heart - $0 } }
        let heatGap = last.temperature.flatMap { value in RunningMath.median(before.compactMap(\.temperature)).map { value - $0 } }
        var evidence = [(tr("Allure"), tr("\(pace(last.pace)), habituellement \(pace(usualPace))")), (tr("Passages"), tr("\(route.passages.count) sur \(distance(route.meters))"))]
        if let heartGap { evidence.append((tr("FC moyenne"), "\(signed(heartGap)) bpm")) }
        if let heatGap { evidence.append((tr("Température"), "\(signed(heatGap)) °C")) }
        let easierHeart = heartGap.map { $0 <= 2 } ?? false
        if gain >= 4, easierHeart, let heatGap, heatGap >= 5 {
            add(.route, .progress, tr("Meilleure performance sur ton parcours habituel malgré \(number(heatGap)) °C de plus"), tr("Le \(day(last.date)), tu as couru plus vite qu’à l’habitude sans fréquence cardiaque plus haute."),
                evidence, sessions: [last.id], priority: 84)
        } else if gain >= 4, easierHeart {
            add(.route, .progress, tr("Plus rapide que d’habitude sur un parcours connu, au même effort"), tr("Le \(day(last.date)), tu as gagné \(number(paceGap(gain))) secondes \(paceUnit) sans fréquence cardiaque plus haute."),
                evidence, sessions: [last.id], priority: 74)
        } else if route.rank(last.id) == 1 {
            add(.route, .progress, tr("Meilleur temps sur un parcours connu"), tr("Le \(day(last.date)), tu as signé ton meilleur passage sur \(route.passages.count)."), evidence, sessions: [last.id], priority: 70)
        } else if let rank = route.rank(last.id) {
            add(.route, .neutral, tr("\(rank)e temps sur \(route.passages.count) passages de ton parcours habituel"), tr("Dernier passage le \(day(last.date))."), evidence, sessions: [last.id], priority: 28)
        }
    }

    // MARK: - Charge

    private mutating func weekly(_ load: TrainingLoad) {
        guard load.isWarm, let ratio = load.ratio, load.days.count >= 49 else {
            pending.append(tr("Variation de charge : 7 semaines d’historique avec fréquence cardiaque."))
            return
        }
        let days = load.days.map(\.load)
        let week = days.suffix(7).reduce(0, +), usual = days.dropLast(7).suffix(42).reduce(0, +) / 6
        guard usual > 0 else { return }
        let change = 100 * (week / usual - 1)
        let evidence = [(tr("7 derniers jours"), number(week)), (tr("Semaine moyenne, sur 6 semaines"), number(usual)), (tr("Fatigue / fond"), number(ratio, 2))]
        if change >= 300 {
            // Après une coupure, la semaine habituelle est presque vide : un pourcentage à quatre chiffres n'apprend rien.
            add(.load, .caution, tr("Tu reprends après une période calme"), tr("Cette semaine est bien plus chargée que les six précédentes. Garde quelques sorties faciles."), evidence,
                caveat: tr("C’est un repère de progressivité. Aucun seuil universel ne prédit une blessure."), priority: 80)
        } else if change >= 30 {
            let gap = change >= 100 ? tr("Elle fait plus du double de") : tr("Elle dépasse de \(number(change)) %")
            add(.load, .caution, tr("Ta charge augmente plus rapidement que d’habitude"), gap + tr(" celle de tes six semaines précédentes."), evidence,
                caveat: tr("C’est un repère de progressivité. Aucun seuil universel ne prédit une blessure."), priority: 78 + min(15, change / 10))
        } else if change <= -45 {
            add(.load, .neutral, tr("Ta charge est nettement plus basse que d’habitude"), tr("Elle est \(number(-change)) % sous celle de tes six semaines précédentes."), evidence,
                caveat: tr("Normal avant une course ou pendant une coupure."), priority: 44)
        }
        if let monotony = load.monotony, monotony >= 2, week >= 0.9 * usual {
            add(.load, .caution, tr("Tes journées d’entraînement se ressemblent beaucoup"), tr("La charge varie peu d’un jour à l’autre : alterner facile et exigeant facilite la récupération."),
                [(tr("Monotonie sur 7 jours"), number(monotony, 1)), (tr("Contrainte"), number(load.strain ?? 0))], caveat: tr("Repère de Foster (1998), à lire avec tes sensations."), priority: 50)
        }
    }

    // MARK: - Répétitions

    private mutating func repetitions() {
        let sessions = between(0...60).filter { $0.repetitions.count >= 4 }
        func fade(_ digest: SessionDigest) -> (percent: Double, count: Int)? {
            guard let middle = RunningMath.median(digest.repetitions.map(\.meters)) else { return nil }
            // Seules les répétitions de même longueur se comparent.
            let paces = digest.repetitions.filter { abs($0.meters - middle) <= 0.15 * middle }.compactMap(\.pace)
            guard paces.count >= 4 else { return nil }
            let head = Array(paces.prefix(paces.count / 2)), tail = Array(paces.suffix(max(1, paces.count / 4)))
            guard let first = RunningMath.mean(head), let last = RunningMath.mean(tail), first > 0 else { return nil }
            return (100 * (last / first - 1), paces.count)
        }
        let measured = sessions.compactMap { item in fade(item).map { (item, $0) } }
        guard let (latest, value) = measured.first else {
            pending.append(tr("Tenue des répétitions : une séance de fractionné récente avec au moins 4 répétitions de même longueur."))
            return
        }
        let slow = measured.prefix(3).filter { $0.1.percent >= 2.5 }.count
        let evidence = [(tr("Dernière séance"), tr("\(day(latest.start)) · \(value.count) répétitions")), (tr("Fin de séance"), tr("\(signed(value.percent, 1)) % sur l’allure")), (tr("Séances concernées"), tr("\(slow) sur les \(min(3, measured.count)) dernières"))]
        if value.percent >= 2.5 {
            add(.intervals, .caution, slow >= 2 ? tr("Tes dernières répétitions ralentissent régulièrement") : tr("Tes dernières répétitions ont ralenti"),
                tr("Le dernier quart est \(number(value.percent, 1)) % plus lent que la première moitié. Partir un peu moins vite ou allonger la récupération aide à tenir l’allure."),
                evidence, sessions: [latest.id], priority: slow >= 2 ? 72 : 58)
        } else if value.percent <= 1, age(latest) <= 21 {
            add(.intervals, .progress, tr("Répétitions bien tenues jusqu’au bout"), tr("L’allure du dernier quart reste à moins de 1 % de celle de la première moitié."), evidence, sessions: [latest.id], priority: 46)
        }
    }

    // MARK: - Projections et records

    private mutating func projection(_ projections: [RaceProjection]) {
        let known = projections.filter { $0.record != nil && $0.confidence >= 45 }
        let names: [Double: String] = [5_000: "5 km", 10_000: "10 km", 15_000: "15 km", 21_097.5: tr("semi-marathon"), 42_195: tr("marathon")]
        func relative(_ item: RaceProjection) -> Double { (item.gap ?? 0) / item.realistic }
        if let item = known.filter({ relative($0) >= 0.01 }).max(by: { relative($0) < relative($1) }), let record = item.record {
            add(.projection, .neutral, tr("Ton record du \(names[item.target] ?? "") reste \(time(record.seconds)), mais ta forme actuelle suggère une estimation plus prudente"),
                tr("Aujourd’hui, la projection réaliste est de \(time(item.realistic))."),
                [(tr("Fourchette"), "\(time(item.range.lowerBound)) – \(time(item.range.upperBound))"), (tr("Confiance"), "\(item.confidence) / 100")]
                    + item.factors.filter { $0.direction == .slower }.prefix(2).map { ($0.title, $0.detail) }, priority: 60)
        }
        if let item = known.filter({ relative($0) <= -0.01 }).min(by: { relative($0) < relative($1) }), let record = item.record {
            add(.projection, .progress, tr("Ta forme actuelle vaut mieux que ton record du \(names[item.target] ?? "")"),
                tr("Projection de \(time(item.realistic)), pour un record de \(time(record.seconds))."),
                [(tr("Écart"), "\(time(record.seconds - item.realistic))"), (tr("Confiance"), "\(item.confidence) / 100")],
                caveat: tr("Une projection n’est pas un résultat : elle suppose un parcours plat, par temps frais, couru à fond."), priority: 68)
        }
    }

    private mutating func records() {
        let efforts = runs.flatMap(\.efforts)
        let groups = Dictionary(grouping: efforts, by: \.target)
        var recent: [UUID: [String]] = [:]
        for meters in SessionRecords.standardDistancesMeters where meters >= 1_000 {
            let board = RunningLeaderboard(target: .meters(meters), efforts: groups[.meters(meters)] ?? [])
            guard let first = board.ranked.first, board.history.count >= 2, now.timeIntervalSince(first.sessionDate) <= 14 * 86_400 else { continue }
            recent[first.sessionID, default: []].append(first.target.label)
        }
        guard let (id, labels) = recent.max(by: { $0.value.count < $1.value.count }), let run = runs.first(where: { $0.id == id }) else { return }
        add(.records, .progress, labels.count == 1 ? tr("Nouveau record sur \(labels[0])") : tr("\(labels.count) nouveaux records le \(day(run.start))"),
            labels.formatted(.list(type: .and).locale(.app)) + ".", [(tr("Séance"), tr("\(distance(run.meters)) en \(time(run.activeSeconds))"))], sessions: [id], priority: 86)
    }

    // MARK: - Progression ou stagnation

    private mutating func trend(_ points: [AerobicTrend.Point]) {
        let recent = points.filter { now.timeIntervalSince($0.date) <= 84 * 86_400 }
        guard recent.count >= 9, let first = recent.first, let last = recent.last, first.value > 0 else {
            pending.append(tr("Évolution de la forme : 12 semaines de sorties régulières avec fréquence cardiaque."))
            return
        }
        // Pente ajustée sur tous les points, plus stable que l'écart entre les extrémités.
        let origin = first.date, x = recent.map { $0.date.timeIntervalSince(origin) / 86_400 }, y = recent.map(\.value)
        let mx = x.reduce(0, +) / Double(x.count), my = y.reduce(0, +) / Double(y.count)
        let slope = zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / max(1, x.reduce(0) { $0 + pow($1 - mx, 2) })
        let change = 100 * slope * 84 / my
        let volume = between(0...84).reduce(0) { $0 + $1.meters }, before = between(84.0001...168).reduce(0) { $0 + $1.meters }
        let evidence = [(tr("Il y a 12 semaines"), number(first.value, 1)), (tr("Aujourd’hui"), number(last.value, 1)), (tr("Volume"), before > 0 ? tr("\(signed(100 * (volume / before - 1))) % sur la période") : distance(volume))]
        if change >= 2 {
            add(.efficiency, .progress, tr("Ta forme aérobie progresse depuis 12 semaines"), tr("VO₂max efficace en hausse d’environ \(number(change, 1)) %."), evidence, caveat: tr("Estimation issue de l’allure et de la fréquence cardiaque, pas un test en laboratoire."), priority: 76)
        } else if change <= -2 {
            add(.efficiency, .caution, tr("Ta forme aérobie recule depuis 12 semaines"), tr("VO₂max efficace en baisse d’environ \(number(-change, 1)) %."), evidence, caveat: tr("Une coupure, la chaleur ou un changement de terrain peuvent l’expliquer."), priority: 64)
        } else if before > 0, abs(volume / before - 1) <= 0.15 {
            add(.stagnation, .neutral, tr("Ta forme est stable depuis 12 semaines, avec un volume inchangé"), tr("Pour relancer la progression, une piste est de changer un seul paramètre : volume, sortie longue ou intensité."),
                evidence, caveat: tr("La stabilité peut aussi être un objectif."), priority: 52)
        }
    }

    // MARK: - Intensités et réglages

    private mutating func intensity(_ load: TrainingLoad) {
        let bands = load.intensity.seconds, total = load.intensity.totalSeconds
        guard total >= 4 * 3_600 else { return }
        let share = bands.map { 100 * $0 / total }
        let evidence = zip([tr("Facile"), tr("Modérée"), tr("Élevée")], share).map { ($0, tr("\(number($1)) %")) }
        if share[1] >= 40, share[0] < 60 {
            add(.intensity, .caution, tr("Beaucoup de temps à intensité modérée ce mois-ci"), tr("Ces allures fatiguent sans apporter autant que le facile ou l’intense. Ralentir les sorties faciles rééquilibre la répartition."),
                evidence, caveat: tr("Repère issu des travaux sur l’entraînement polarisé et pyramidal ; la répartition idéale dépend de la période."), priority: 56)
        } else if share[0] >= 75 {
            add(.intensity, .progress, tr("\(number(share[0])) % de ton temps est couru à intensité facile"), tr("Une base facile large laisse de la place aux séances exigeantes."), evidence, priority: 26)
        }
    }

    private mutating func heartSetting() {
        // Une FC maximale tirée des séances se corrige d'elle-même.
        guard settings.manualHeartProfile == true else { return }
        let limit = Double(settings.maxHeartRateBpm)
        let above = between(0...365).filter { ($0.maxHeart ?? 0) >= limit + 3 && ($0.maxHeart ?? 0) <= 225 }
        guard above.count >= 2, let top = above.compactMap(\.maxHeart).max() else { return }
        add(.settings, .caution, tr("Ta fréquence cardiaque maximale réglée semble trop basse"), tr("Elle est de \(number(limit)) bpm, mais \(above.count) séances l’ont dépassée d’au moins 3 bpm cette année."),
            [(tr("Maximum observé"), "\(number(top)) bpm"), (tr("Effet"), tr("zones, charge et projections"))], caveat: tr("Un pic isolé peut venir du capteur : vérifie les courbes avant de changer le réglage."),
            sessions: above.prefix(3).map(\.id), priority: 88)
    }

    // MARK: - Chaleur

    private mutating func heat() {
        // Résidu de chaque sortie par rapport à la forme du moment, puis pente avec la chaleur au-delà de 15 °C.
        let byID = Dictionary(runs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let samples = profile.trend.samples.compactMap { sample -> (x: Double, y: Double)? in
            guard let temperature = byID[sample.id]?.temperature, let level = profile.trend.level(at: sample.date.addingTimeInterval(21 * 86_400)) ?? profile.trend.level(at: sample.date) else { return nil }
            return (max(0, temperature - 15), 100 * (sample.value / level.value - 1))
        }
        guard samples.count >= 20, samples.filter({ $0.x >= 7 }).count >= 5, samples.filter({ $0.x == 0 }).count >= 5 else {
            pending.append(tr("Effet de la chaleur : 20 sorties avec météo, dont 5 au-dessus de 22 °C."))
            return
        }
        let n = Double(samples.count), mx = samples.reduce(0) { $0 + $1.x } / n, my = samples.reduce(0) { $0 + $1.y } / n
        let sxx = samples.reduce(0) { $0 + pow($1.x - mx, 2) }, slope = samples.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) } / sxx
        let residual = samples.reduce(0) { $0 + pow($1.y - my - slope * ($1.x - mx), 2) } / (n - 2)
        let error = (residual / sxx).squareRoot()
        guard slope < -0.1, -slope > 2.5 * error, let speed = profile.thresholdSpeed else { return }
        let cost = 1000 / (speed * 0.85) * -slope * 10 / 100
        add(.heat, .neutral, tr("La chaleur te coûte environ \(number(paceGap(cost))) secondes \(paceUnit) à 25 °C"), tr("À fréquence cardiaque égale, ton efficacité baisse de \(number(-slope, 1)) % par degré au-dessus de 15 °C."),
            [(tr("Sorties analysées"), "\(samples.count)"), (tr("Précision"), tr("± \(number(2 * error, 1)) % par degré"))], caveat: tr("Humidité, soleil et acclimatation ne sont pas séparés."), priority: 40)
    }

    // MARK: - Technique et montées

    private mutating func technique() {
        let long = between(0...90).filter { $0.activeSeconds >= 3_600 && $0.repetitions.count < 3 }
        func fade(_ key: String) -> Sample? {
            let values = long.compactMap { $0.fades[key]?.percent }
            return values.count >= 4 ? Sample(values) : nil
        }
        guard let stride = fade("stride") else { return }
        let error = (stride.variance / Double(stride.count)).squareRoot()
        guard stride.mean <= -2.5, -stride.mean > 2 * error else { return }
        var evidence = [(tr("Foulée"), tr("\(signed(stride.mean, 1)) % · \(stride.count) sorties"))]
        if let cadence = fade("cadence") { evidence.append((tr("Cadence"), tr("\(signed(cadence.mean, 1)) %"))) }
        if let contact = fade("contact") { evidence.append((tr("Contact au sol"), tr("\(signed(contact.mean, 1)) %"))) }
        add(.technique, .caution, tr("En fin de sortie longue, ta foulée raccourcit de \(number(-stride.mean, 1)) %"), tr("Comparaison du dernier tiers au premier tiers, sur les sorties d’une heure et plus."), evidence,
            caveat: tr("Un ralentissement volontaire ou une montée finale raccourcissent aussi la foulée."), priority: 42)
    }

    private mutating func climbing() {
        func rates(_ days: ClosedRange<Double>) -> [Double] {
            between(days).flatMap(\.climbs).filter { $0.gain >= 25 && $0.grade >= 0.04 }.compactMap(\.ascentRate).filter { (150...2_500).contains($0) }
        }
        let new = rates(0...60), old = rates(61...180)
        guard new.count >= 5, old.count >= 5 else { return }
        let a = Sample(new), b = Sample(old), change = 100 * (a.mean / b.mean - 1)
        guard abs(change) >= 5, abs(a.mean - b.mean) > 2 * a.error(b) else { return }
        add(.climbing, change > 0 ? .progress : .neutral, tr("Tu montes \(number(abs(change))) % plus \(change > 0 ? tr("vite") : tr("lentement")) que les mois précédents"), tr("Vitesse ascensionnelle moyenne sur les montées d’au moins 25 m à 4 %."),
            [(tr("2 derniers mois"), tr("\(number(a.mean)) m/h · \(a.count) montées")), (tr("4 mois d’avant"), tr("\(number(b.mean)) m/h · \(b.count) montées"))], caveat: tr("La pente moyenne des montées peut différer entre les deux périodes."), priority: 38)
    }

    // MARK: - Récupération

    private mutating func rest(_ days: [WellnessDay], load: TrainingLoad) {
        guard days.contains(where: { !$0.isEmpty }) else {
            pending.append(tr("Récupération : porter la montre la nuit pour mesurer sommeil et variabilité cardiaque."))
            return
        }
        let state = Readiness(days, load: load, now: now)
        if let hrv = state.variability, let resting = state.resting, hrv.z <= -1, resting.z >= 1 {
            add(.recovery, .caution, tr("Variabilité cardiaque basse et FC au repos haute cette semaine"), tr("Les deux repères s’écartent ensemble de ton habitude : une semaine plus légère est l’option prudente."),
                [(tr("Variabilité"), tr("\(number(hrv.recent)) ms, habituellement \(number(hrv.mean)) ms")), (tr("FC au repos"), tr("\(number(resting.recent)) bpm, habituellement \(number(resting.mean)) bpm"))],
                caveat: tr("Stress, alcool, maladie ou chaleur ont le même effet. Ce n’est pas un diagnostic."), priority: 92)
        }
        if let sleep = state.sleep, sleep.debt >= 6 * 3_600 {
            add(.sleep, .caution, tr("Tu cumules \(number(sleep.debt / 3_600)) heures de sommeil en retard"), tr("Sur \(sleep.nights) nuits mesurées en deux semaines, pour un besoin estimé à \(Readiness.hours(sleep.need))."),
                [(tr("Nuit habituelle"), Readiness.hours(sleep.median))], caveat: tr("Le besoin réel varie d’une personne à l’autre."), priority: 65)
        }
        // Sommeil et efficacité du lendemain.
        let calendar = Calendar.current
        let nights = Dictionary(days.compactMap { day in day.sleepSeconds.map { (calendar.startOfDay(for: day.day), $0 / 3_600) } }, uniquingKeysWith: { a, _ in a })
        let pairs = profile.trend.samples.compactMap { sample -> (Double, Double)? in
            guard now.timeIntervalSince(sample.date) <= 180 * 86_400, let night = nights[calendar.startOfDay(for: sample.date)],
                  let level = profile.trend.level(at: sample.date) else { return nil }
            return (night, sample.value / level.value)
        }
        guard pairs.count >= 20 else {
            pending.append(tr("Lien entre sommeil et performance : 20 sorties précédées d’une nuit mesurée (\(pairs.count) actuellement)."))
            return
        }
        let r = Self.correlation(pairs)
        // Seuil de signification approché : r·√(n−2)/√(1−r²) > 2,1.
        guard abs(r) >= 0.3, abs(r) * Double(pairs.count - 2).squareRoot() / (1 - r * r).squareRoot() > 2.1 else { return }
        add(.sleep, .neutral, r > 0 ? tr("Tes sorties sont plus efficaces après les nuits les plus longues") : tr("Tes sorties ne profitent pas des nuits les plus longues"),
            tr("Une association ressort entre la durée de la nuit et l’efficacité du lendemain."), [(tr("Corrélation"), tr("r = \(number(r, 2)) sur \(pairs.count) sorties"))],
            caveat: tr("Une corrélation n’est pas une cause : le jour de la semaine ou le type de séance peuvent jouer."), priority: 45)
    }

    static func correlation(_ pairs: [(Double, Double)]) -> Double {
        let n = Double(pairs.count), mx = pairs.reduce(0) { $0 + $1.0 } / n, my = pairs.reduce(0) { $0 + $1.1 } / n
        let xy = pairs.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let xx = pairs.reduce(0) { $0 + pow($1.0 - mx, 2) }, yy = pairs.reduce(0) { $0 + pow($1.1 - my, 2) }
        return xx > 0 && yy > 0 ? xy / (xx * yy).squareRoot() : 0
    }

    private func time(_ seconds: Double) -> String { Formatters.duration_string(seconds: seconds) }
}
