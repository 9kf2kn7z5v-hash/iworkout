import Foundation

/// Mesures d'une nuit et du jour qui suit. Une mesure absente reste nil.
public struct WellnessDay: Identifiable, Codable, Hashable, Sendable {
    /// Jour du réveil, à minuit.
    public let day: Date
    public var sleepSeconds: Double?
    public var deepSeconds: Double?
    public var remSeconds: Double?
    public var awakeSeconds: Double?
    /// Variabilité SDNN pendant la nuit (ms). Mesures de la journée seulement pour qui ne porte pas la montre la nuit.
    public var hrv: Double?
    public var restingHeart: Double?
    public var nightHeart: Double?
    public var respiratoryRate: Double?
    public var wristTemperature: Double?
    /// Fin de la nuit mesurée.
    public var wokeAt: Date?
    /// Heure de la mesure la plus récente de la journée, tous capteurs confondus.
    public var measuredAt: Date?
    public var id: Date { day }

    public init(day: Date, sleepSeconds: Double? = nil, deepSeconds: Double? = nil, remSeconds: Double? = nil, awakeSeconds: Double? = nil,
                hrv: Double? = nil, restingHeart: Double? = nil, nightHeart: Double? = nil, respiratoryRate: Double? = nil, wristTemperature: Double? = nil) {
        self.day = day
        self.sleepSeconds = sleepSeconds
        self.deepSeconds = deepSeconds
        self.remSeconds = remSeconds
        self.awakeSeconds = awakeSeconds
        self.hrv = hrv
        self.restingHeart = restingHeart
        self.nightHeart = nightHeart
        self.respiratoryRate = respiratoryRate
        self.wristTemperature = wristTemperature
    }

    public var isEmpty: Bool {
        sleepSeconds == nil && hrv == nil && restingHeart == nil && nightHeart == nil && respiratoryRate == nil && wristTemperature == nil
    }
}

/// Situation d'une mesure par rapport à l'habitude de la personne.
///
/// Référence : moyenne et écart type des 60 jours précédents, hors 7 derniers jours. Pour la
/// variabilité cardiaque, le calcul porte sur le logarithme de la SDNN, dont la distribution est
/// asymétrique (Plews et coll., 2013). Il faut 14 jours de référence et 3 valeurs récentes.
public struct PersonalBaseline: Sendable {
    public let mean: Double
    public let deviation: Double
    /// Moyenne des 7 derniers jours.
    public let recent: Double
    public let latest: Double?
    public let days: Int
    /// Écart des 7 derniers jours, en écarts types de la référence.
    public let z: Double
    /// Bande habituelle, dans l'unité de la mesure.
    public let band: ClosedRange<Double>

    public static let minimumDays = 14
    /// Demi-largeur de la bande habituelle, en écarts types.
    static let bandWidth = 0.75
    private let average: Double
    private let logarithmic: Bool

    public enum Level: Sendable { case low, usual, high }

    private func deviations(_ value: Double) -> Double {
        guard value > 0 || !logarithmic else { return -.infinity }
        return ((logarithmic ? log(value) : value) - average) / deviation
    }

    /// Place d'une valeur par rapport à la bande.
    public func level(_ value: Double) -> Level {
        let gap = deviations(value)
        return gap < -Self.bandWidth ? .low : gap > Self.bandWidth ? .high : .usual
    }

    /// Position de 0 à 1 sur une échelle centrée sur l'habitude, large de 2,5 écarts types de chaque côté.
    public func place(_ value: Double) -> Double { min(1, max(0, 0.5 + deviations(value) / 5)) }

    public init?(_ values: [(day: Date, value: Double)], now: Date, logarithmic: Bool = false, floor: Double) {
        let usable = values.filter { $0.value.isFinite && $0.value > 0 && $0.day <= now }.sorted { $0.day < $1.day }
        let week = usable.filter { now.timeIntervalSince($0.day) < 7 * 86_400 }
        let reference = usable.filter { (7 * 86_400..<67 * 86_400).contains(now.timeIntervalSince($0.day)) }
        guard reference.count >= Self.minimumDays, week.count >= 3 else { return nil }
        func scale(_ value: Double) -> Double { logarithmic ? log(value) : value }
        func restore(_ value: Double) -> Double { logarithmic ? exp(value) : value }
        let source = reference.map { scale($0.value) }
        let average = source.reduce(0, +) / Double(source.count)
        let spread = max(floor, SessionRecords.standard_deviation(source))
        let current = week.map { scale($0.value) }.reduce(0, +) / Double(week.count)
        self.average = average
        self.logarithmic = logarithmic
        mean = restore(average)
        deviation = spread
        recent = restore(current)
        latest = usable.last?.value
        days = reference.count
        z = (current - average) / spread
        band = restore(average - Self.bandWidth * spread)...restore(average + Self.bandWidth * spread)
    }
}

/// Dette de sommeil sur 14 nuits, par rapport au besoin retenu.
public struct SleepBalance: Sendable {
    public let need: Double
    public let median: Double
    public let nights: Int
    /// Heures manquantes cumulées, les nuits plus longues venant en déduction.
    public let debt: Double
    public let lastNight: Double?

    /// Besoin par défaut : la médiane personnelle, bornée aux 7 à 9 h recommandées aux adultes.
    public init?(_ days: [WellnessDay], now: Date) {
        let known = days.filter { $0.day <= now }.compactMap { day in day.sleepSeconds.map { (day.day, $0) } }.filter { $0.1 >= 3_600 }
        guard known.count >= 7, let middle = RunningMath.median(known.suffix(60).map(\.1)) else { return nil }
        median = middle
        need = min(9 * 3_600, max(7 * 3_600, middle))
        let recent = known.filter { now.timeIntervalSince($0.0) < 14 * 86_400 }
        nights = recent.count
        guard nights >= 5 else { return nil }
        var total = 0.0
        for (_, seconds) in recent.sorted(by: { $0.0 < $1.0 }) { total = max(0, total + need - seconds) }
        debt = total
        // `day` est le minuit du réveil : au-delà de 28 h, ce serait l'avant-dernière nuit.
        lastNight = known.max { $0.0 < $1.0 }.flatMap { now.timeIntervalSince($0.0) < 28 * 3_600 ? $0.1 : nil }
    }
}

/// Récupération à l'entraînement : quatre composantes visibles, jamais un score opaque.
///
/// Indicateur propre à iWorkout. Chaque composante vaut 70 à l'habitude de la personne, 100 à un
/// écart type favorable et 0 à deux écarts types et demi défavorables. La valeur est la moyenne
/// pondérée des composantes disponibles. Sans mesure nocturne exploitable, elle n'est pas calculée.
/// Elle ne pose aucun diagnostic.
public struct Readiness: Sendable {
    public struct Component: Identifiable, Sendable {
        public enum Kind: String, CaseIterable, Sendable { case variability, restingHeart, sleep, load }
        public let kind: Kind
        /// 0 à 100, nil si la mesure manque.
        public let score: Double?
        public let value: String
        public let detail: String
        public var id: Kind { kind }
        public var title: String {
            switch kind {
            case .variability: tr("Variabilité cardiaque")
            case .restingHeart: tr("FC au repos")
            case .sleep: tr("Sommeil")
            case .load: tr("Charge récente")
            }
        }
        public var weight: Double {
            switch kind {
            case .variability: 0.30
            case .restingHeart: 0.20
            case .sleep: 0.25
            case .load: 0.25
            }
        }
    }

    public let components: [Component]
    public let score: Int?
    public let variability: PersonalBaseline?
    public let resting: PersonalBaseline?
    public let sleep: SleepBalance?
    /// Mesures sortant nettement de l'habitude, sans interprétation médicale.
    public let unusual: [String]

    public var label: String {
        guard let score else { return tr("Indisponible") }
        return score >= 80 ? tr("Élevée") : score >= 60 ? tr("Normale") : score >= 40 ? tr("Réduite") : tr("Faible")
    }
    /// Ce que l'indicateur suggère, formulé comme une piste.
    public var advice: String? {
        guard let score else { return nil }
        switch score {
        case 80...: return tr("Tes repères sont favorables à une séance exigeante.")
        case 60..<80: return tr("Rien ne sort de ton habitude.")
        case 40..<60: return tr("Une séance facile est l’option prudente aujourd’hui.")
        default: return tr("Plusieurs repères sont défavorables : repos ou récupération active.")
        }
    }

    static func points(_ z: Double) -> Double { min(100, max(0, z >= 0 ? 70 + 30 * z : 70 + 28 * z)) }

    public init(_ days: [WellnessDay], load: TrainingLoad?, now: Date) {
        self.init(days, ratio: load?.ratio, form: load?.today?.form, now: now)
    }

    init(_ days: [WellnessDay], ratio: Double?, form: Double?, now: Date) {
        variability = PersonalBaseline(days.compactMap { day in day.hrv.map { (day.day, $0) } }, now: now, logarithmic: true, floor: 0.05)
        resting = PersonalBaseline(days.compactMap { day in (day.restingHeart ?? day.nightHeart).map { (day.day, $0) } }, now: now, floor: 1)
        sleep = SleepBalance(days, now: now)

        var parts: [Component] = []
        if let variability {
            let state = variability.z < -0.75 ? tr("sous ta plage habituelle") : variability.z > 0.75 ? tr("au-dessus de ta plage habituelle") : tr("dans ta plage habituelle")
            parts.append(Component(kind: .variability, score: Self.points(variability.z), value: "\(Int(variability.recent.rounded())) ms",
                                   detail: tr("Moyenne sur 7 jours, \(state) (\(Int(variability.band.lowerBound.rounded()))–\(Int(variability.band.upperBound.rounded())) ms).")))
        } else {
            parts.append(Component(kind: .variability, score: nil, value: "—", detail: tr("Il faut 14 jours de référence et 3 mesures cette semaine.")))
        }
        if let resting {
            let gap = resting.recent - resting.mean
            parts.append(Component(kind: .restingHeart, score: Self.points(-resting.z), value: "\(Int(resting.recent.rounded())) bpm",
                                   detail: abs(gap) < 0.5 ? tr("Égale à ton habitude.") : tr("\(Formatters.number_string(abs(gap), decimals: 1)) bpm \(gap > 0 ? tr("au-dessus") : tr("en dessous")) de ton habitude.")))
        } else {
            parts.append(Component(kind: .restingHeart, score: nil, value: "—", detail: tr("Il faut 14 jours de référence et 3 mesures cette semaine.")))
        }
        if let sleep {
            // Cinq heures de dette sur 14 nuits valent un écart défavorable complet.
            let missing = sleep.debt / 3_600, night = sleep.lastNight.map { ($0 - sleep.need) / 3_600 } ?? 0
            let points = Self.points(max(-2.5, min(1, 0.5 - missing / 5 + max(-1.5, min(0.5, night / 2)))))
            parts.append(Component(kind: .sleep, score: points, value: sleep.lastNight.map(Self.hours) ?? Self.hours(sleep.median),
                                   detail: tr("\(sleep.lastNight == nil ? tr("Nuit habituelle ; dernière nuit non mesurée. ") : "")Dette sur 14 nuits : \(Self.hours(sleep.debt)), pour un besoin de \(Self.hours(sleep.need)).")))
        } else {
            parts.append(Component(kind: .sleep, score: nil, value: "—", detail: tr("Il faut au moins 7 nuits mesurées, dont 5 récentes.")))
        }
        if let ratio, let form {
            parts.append(Component(kind: .load, score: Self.points(max(-2.5, min(1, (1.05 - ratio) * 2.5))),
                                   value: Formatters.number_string(ratio, decimals: 2),
                                   detail: tr("Fatigue sur 7 jours rapportée au fond. Forme : \(form > 0 ? "+" : "")\(Int(form.rounded())).")))
        } else {
            parts.append(Component(kind: .load, score: nil, value: "—", detail: tr("Il faut 42 jours d’entraînement avec fréquence cardiaque.")))
        }
        components = parts
        let known = parts.compactMap { part in part.score.map { (part.weight, $0) } }
        let body = parts.contains { $0.kind != .load && $0.score != nil }
        let weight = known.reduce(0) { $0 + $1.0 }
        score = body && weight >= 0.45 ? Int((known.reduce(0) { $0 + $1.0 * $1.1 } / weight).rounded()) : nil

        var alerts: [String] = []
        if let resting, resting.z >= 2 { alerts.append(tr("FC au repos nettement plus haute que d’habitude depuis une semaine.")) }
        if let variability, variability.z <= -2 { alerts.append(tr("Variabilité cardiaque nettement plus basse que d’habitude depuis une semaine.")) }
        if let breathing = PersonalBaseline(days.compactMap { day in day.respiratoryRate.map { (day.day, $0) } }, now: now, floor: 0.3), breathing.z >= 2 {
            alerts.append(tr("Fréquence respiratoire nocturne plus haute que d’habitude."))
        }
        if let wrist = PersonalBaseline(days.compactMap { day in day.wristTemperature.map { (day.day, $0) } }, now: now, floor: 0.15), wrist.z >= 2 {
            alerts.append(tr("Température nocturne au poignet plus haute que d’habitude."))
        }
        unusual = alerts
    }

    static func hours(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : tr("\(minutes / 60) h \(String(format: "%02d", minutes % 60))")
    }
}
