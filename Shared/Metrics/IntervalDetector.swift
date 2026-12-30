import Foundation

/// Répétition rapide repérée dans une séance libre.
public struct Repetition: Identifiable, Hashable, Codable, Sendable {
    public let start: Date
    public let seconds: Double
    public let meters: Double
    /// Temps lent jusqu'à la répétition suivante, nil pour la dernière.
    public let recovery: Double?
    public var id: Date { start }
    public var end: Date { start.addingTimeInterval(seconds) }
    public var pace: Double? { RunningMath.pace_sec_per_km(active_seconds: seconds, distance_meters: meters) }

    public init(start: Date, seconds: Double, meters: Double, recovery: Double?) {
        self.start = start
        self.seconds = seconds
        self.meters = meters
        self.recovery = recovery
    }
}

/// Détection des fractionnés à partir de la seule distance cumulée.
///
/// La vitesse est lissée sur 15 s. Un seuil sépare les allures lentes et rapides en
/// minimisant la variance interne des deux groupes (méthode d'Otsu). Le résultat n'est
/// retenu que si les deux groupes diffèrent de 18 % au moins et qu'au moins trois
/// efforts de 15 s à 20 min alternent avec des récupérations.
/// Limites : un parcours très vallonné peut imiter un fractionné, et des répétitions
/// de moins de 15 s ne sont pas séparables avec les mesures de distance disponibles.
public enum IntervalDetector {
    static let step = 5.0
    static let smoothing = 15.0
    public static let minimumContrast = 1.18
    static let minimumRepetition = 15.0
    static let maximumRepetition = 1_200.0
    static let minimumRecovery = 10.0

    public static func detect(distance: [MetricSample], start: Date, end: Date, pauses: [PauseInterval] = []) -> [Repetition] {
        let series = SessionRecords.normalized_distance_series(distance)
        let total = end.timeIntervalSince(start)
        guard series.count >= 20, total >= 300, total <= 86_400 else { return [] }
        let origin = start.timeIntervalSinceReferenceDate
        let times = series.map { $0.timestamp.timeIntervalSinceReferenceDate - origin }
        let values = series.map(\.value)
        // Des mesures trop espacées ne permettent pas de situer une répétition.
        let gaps = zip(times, times.dropFirst()).map { $1 - $0 }
        guard let typical = RunningMath.median(gaps), typical <= 12 else { return [] }

        let count = Int(total / step)
        var index = 0
        func meters(at time: Double, from hint: inout Int) -> Double {
            while hint + 1 < times.count && times[hint + 1] <= time { hint += 1 }
            guard time > times[0] else { return values[0] }
            guard hint + 1 < times.count else { return values[values.count - 1] }
            let span = times[hint + 1] - times[hint]
            return values[hint] + (values[hint + 1] - values[hint]) * max(0, min(1, (time - times[hint]) / span))
        }
        var ahead = 0
        var speeds: [Double] = []
        speeds.reserveCapacity(count)
        for i in 0..<count {
            let middle = (Double(i) + 0.5) * step
            let low = max(0, middle - smoothing / 2), high = min(total, middle + smoothing / 2)
            let a = meters(at: low, from: &index), b = meters(at: high, from: &ahead)
            speeds.append(max(0, (b - a) / (high - low)))
        }
        // Une pause compte comme une récupération, jamais comme un trou de mesure.
        for pause in pauses {
            let from = Int((pause.start.timeIntervalSinceReferenceDate - origin) / step)
            let to = Int((pause.end.timeIntervalSinceReferenceDate - origin) / step)
            if to >= from { for i in max(0, from)...max(0, to) where i < speeds.count { speeds[i] = 0 } }
        }
        guard let threshold = split(speeds.filter { $0 > 1.2 && $0 < 13 }) else { return [] }

        // Hystérésis : un ralentissement de moins de 10 s ne coupe pas un effort.
        var runs: [(Int, Int)] = []
        var open: Int?
        for i in speeds.indices {
            if speeds[i] >= threshold { if open == nil { open = i } }
            else if let begin = open { runs.append((begin, i)); open = nil }
        }
        if let begin = open { runs.append((begin, speeds.count)) }
        var merged: [(Int, Int)] = []
        for run in runs {
            if let last = merged.last, Double(run.0 - last.1) * step < minimumRecovery { merged[merged.count - 1].1 = run.1 }
            else { merged.append(run) }
        }
        let kept = merged.filter { (minimumRepetition...maximumRepetition).contains(Double($0.1 - $0.0) * step) }
        // Un long passage rapide continu relève du seuil ou de la course, pas du fractionné.
        let fast = merged.reduce(0) { $0 + Double($1.1 - $1.0) * step }
        let useful = kept.reduce(0) { $0 + Double($1.1 - $1.0) * step }
        guard kept.count >= 3, useful >= 0.6 * fast else { return [] }

        var left = 0, right = 0
        return kept.enumerated().map { item in
            let from = Double(item.element.0) * step, to = min(total, Double(item.element.1) * step)
            let a = meters(at: from, from: &left), b = meters(at: to, from: &right)
            let next = item.offset + 1 < kept.count ? Double(kept[item.offset + 1].0) * step - to : nil
            return Repetition(start: start.addingTimeInterval(from), seconds: to - from, meters: max(0, b - a), recovery: next)
        }
    }

    /// Seuil d'Otsu entre deux groupes d'allures, nil s'ils ne sont pas distincts.
    static func split(_ speeds: [Double]) -> Double? {
        guard speeds.count >= 40, let low = speeds.min(), let high = speeds.max(), high > low else { return nil }
        let bins = 48
        let width = (high - low) / Double(bins)
        var counts = [Double](repeating: 0, count: bins)
        for speed in speeds { counts[min(bins - 1, Int((speed - low) / width))] += 1 }
        let centers = (0..<bins).map { low + (Double($0) + 0.5) * width }
        let total = Double(speeds.count)
        let sum = zip(counts, centers).reduce(0) { $0 + $1.0 * $1.1 }
        var weight = 0.0, partial = 0.0, best = 0.0, chosen: Int?
        var means = (low: 0.0, high: 0.0), share = 0.0
        for i in 0..<(bins - 1) {
            weight += counts[i]
            partial += counts[i] * centers[i]
            guard weight > 0, weight < total else { continue }
            let below = partial / weight, above = (sum - partial) / (total - weight)
            let between = weight * (total - weight) * pow(above - below, 2)
            if between > best {
                best = between
                chosen = i
                means = (below, above)
                share = weight / total
            }
        }
        guard let chosen, means.low > 0, means.high / means.low >= minimumContrast, (0.12...0.94).contains(share) else { return nil }
        return low + Double(chosen + 1) * width
    }
}

/// Nature probable d'une séance, déduite des mesures ou déclarée par la personne.
public enum SessionKind: String, Codable, CaseIterable, Sendable {
    case recovery, easy, long, tempo, intervals, progressive, race, unknown

    public var label: String {
        switch self {
        case .recovery: tr("Récupération")
        case .easy: tr("Endurance")
        case .long: tr("Sortie longue")
        case .tempo: tr("Seuil")
        case .intervals: tr("Fractionné")
        case .progressive: tr("Progressif")
        case .race: tr("Compétition")
        case .unknown: tr("Non classée")
        }
    }

    public var symbol: String {
        switch self {
        case .recovery: "leaf.fill"
        case .easy: "figure.run"
        case .long: "road.lanes"
        case .tempo: "gauge.with.dots.needle.67percent"
        case .intervals: "waveform.path"
        case .progressive: "chart.line.uptrend.xyaxis"
        case .race: "flag.checkered"
        case .unknown: "questionmark.circle"
        }
    }

    /// Séance dont l'intensité rend la performance exploitable pour une projection.
    public var isDemanding: Bool { self == .race || self == .tempo || self == .intervals }

    /// Règles appliquées dans l'ordre :
    /// 1. le type déclaré l'emporte ; 2. trois répétitions repérées : fractionné ;
    /// 3. un tiers du temps au moins en Z4–Z5 : seuil ; 4. dernier tiers 6 % plus rapide
    /// que le premier, sans retour en arrière : progressif ; 5. 90 min ou 16 km : sortie
    /// longue ; 6. 45 min au plus et 60 % du temps en Z1 : récupération ; 7. sinon endurance.
    public static func classify(_ digest: SessionDigest, zones: HeartRateZones) -> SessionKind {
        guard digest.isRun, digest.activeSeconds > 0, digest.meters > 0 else { return .unknown }
        switch digest.intent {
        case .race: return .race
        case .intervals: return .intervals
        case .threshold: return .tempo
        case .recovery: return .recovery
        case .endurance: return digest.activeSeconds >= 5_400 || digest.meters >= 16_000 ? .long : .easy
        case .free, nil: break
        }
        if digest.repetitions.count >= 3 { return .intervals }
        if digest.hasReliableHeart {
            let byZone = digest.zoneSeconds(zones)
            let total = byZone.values.reduce(0, +)
            let hard = (byZone[4] ?? 0) + (byZone[5] ?? 0)
            if total > 0, hard >= 900, hard / total >= 0.33 { return .tempo }
            if digest.isProgressive { return .progressive }
            if digest.activeSeconds >= 5_400 || digest.meters >= 16_000 { return .long }
            if digest.activeSeconds <= 2_700, total > 0, (byZone[1] ?? 0) / total >= 0.6 { return .recovery }
            return .easy
        }
        if digest.isProgressive { return .progressive }
        return digest.activeSeconds >= 5_400 || digest.meters >= 16_000 ? .long : .easy
    }
}

extension SessionDigest {
    public var isProgressive: Bool {
        guard thirdSpeeds.count == 3, thirdSpeeds[0] > 0, activeSeconds >= 1_500 else { return false }
        return thirdSpeeds[2] >= 1.06 * thirdSpeeds[0] && thirdSpeeds[1] >= thirdSpeeds[0] && thirdSpeeds[2] >= thirdSpeeds[1]
    }

    public func kind(_ settings: AppSettings) -> SessionKind { SessionKind.classify(self, zones: settings.heartRateZones) }
}
