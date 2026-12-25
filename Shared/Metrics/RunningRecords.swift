import Foundation

/// Une seule performance par séance et par défi. Les indices ne conservent
/// ni les coordonnées GPS ni les séries de santé.
public struct RunningEffort: Identifiable, Hashable, Codable, Sendable {
    public enum Target: Codable, Hashable, Sendable {
        case meters(Double)
        case seconds(TimeInterval)

        public var label: String {
            switch self {
            case .meters(let value): SessionRecords.distanceLabel(value)
            case .seconds(let value): "\(Formatters.number_string(value / 60, decimals: 0)) min"
            }
        }
        public var isDistance: Bool {
            if case .meters = self { return true }
            return false
        }
    }

    public enum Setting: String, Codable, Sendable {
        case indoor = "Intérieur"
        case outdoor = "Extérieur"
        case unknown = "Lieu inconnu"
    }

    public enum Source: String, Codable, Sendable {
        case distance = "Distance cumulée"
        case gps = "Tracé GPS"
        case summary = "Durée de la séance entière"
    }

    public let target: Target
    public let sessionID: UUID
    public let sessionDate: Date
    public let start: Date
    public let seconds: TimeInterval
    public let meters: Double
    public let source: Source
    public let setting: Setting
    public let intent: SessionIntent?
    /// Fréquence cardiaque et relief du segment. Nil si la séance n'a pas été relue en détail.
    public var context: EffortContext? = nil
    public var id: String { "\(sessionID.uuidString)-\(target)" }
    public var end: Date { start.addingTimeInterval(seconds) }
    public var pace: Double { seconds * 1000 / meters }
    public var score: Double { target.isDistance ? -seconds : meters }

    /// Lieu de la séance : déclaré par la source, sinon déduit du tracé.
    public static func setting(of session: RunningSession, indoor: Bool? = nil) -> Setting {
        if let indoor { return indoor ? .indoor : .outdoor }
        if session.locationTypeName.localizedCaseInsensitiveContains("intérieur") ||
            session.locationTypeName.localizedCaseInsensitiveContains("tapis") { return .indoor }
        if session.gpsPoints.count > 1 || (session.sourceDevice != HealthWorkoutImporter.sourceDevice &&
                                            session.locationTypeName == "Extérieur") { return .outdoor }
        return .unknown
    }

    public static func analyze(_ session: RunningSession, indoor: Bool? = nil) -> [RunningEffort] {
        let elapsed = session.endDate.timeIntervalSince(session.startDate)
        guard elapsed.isFinite, elapsed > 0 else { return [] }
        let resolved = DistanceSeriesResolver.resolve(session)
        let samples = resolved.samples.filter { $0.timestamp >= session.startDate && $0.timestamp <= session.endDate }
        let measured = (samples.last?.value ?? 0) - (samples.first?.value ?? 0)
        let declared = session.distanceMeters.isFinite && session.distanceMeters > 0 ? session.distanceMeters : measured
        guard declared > 0, declared.isFinite else { return [] }
        // Un unique intervalle agrégé ne révèle aucun effort à l'intérieur de la séance.
        // On écarte aussi une série manifestement surcomptée, p. ex. deux capteurs cumulés.
        let series = samples.count >= 3 && measured <= declared * 1.05 ? samples : []
        let setting = Self.setting(of: session, indoor: indoor)

        func effort(_ target: Target, _ interval: SessionRecords.Window) -> RunningEffort? {
            // Les pointes GPS impossibles ne doivent pas devenir des records personnels.
            guard interval.meters <= declared, interval.meters / interval.seconds <= 13,
                  interval.seconds <= elapsed + 0.001 else { return nil }
            let source: Source = interval.start == nil ? .summary : resolved.source == .recorded ? .distance : .gps
            return RunningEffort(target: target, sessionID: session.id, sessionDate: session.startDate,
                                 start: interval.start ?? session.startDate, seconds: interval.seconds,
                                 meters: interval.meters, source: source, setting: setting, intent: session.intent)
        }

        var results: [RunningEffort] = []
        for meters in SessionRecords.standardDistancesMeters where meters <= declared {
            if Task.isCancelled { return [] }
            if let interval = SessionRecords.recordWindow(series, meters: meters, total: declared, elapsed: elapsed),
               let record = effort(.meters(meters), interval) {
                results.append(record)
            }
        }
        for seconds in SessionRecords.standardDurationsSeconds where seconds <= elapsed {
            if Task.isCancelled { return [] }
            var interval = SessionRecords.bestWindow(series, span: seconds, fixedTime: true)
            if interval == nil && elapsed == seconds {
                interval = SessionRecords.Window(start: nil, seconds: elapsed, meters: declared)
            }
            if let interval, let record = effort(.seconds(seconds), interval) { results.append(record) }
        }
        return results
    }
}

public struct RunningLeaderboard: Identifiable, Sendable {
    public let target: RunningEffort.Target
    /// Toutes les performances triées de la meilleure à la moins bonne.
    public let ranked: [RunningEffort]
    /// Les records successifs, du plus récent au plus ancien.
    public let history: [RunningEffort]
    public let annual: [RunningEffort]
    public var id: RunningEffort.Target { target }

    public init(target: RunningEffort.Target, efforts: [RunningEffort], calendar: Calendar = .current) {
        self.target = target
        var sessions = Set<UUID>()
        ranked = efforts.filter { $0.target == target }.sorted { a, b in
            if a.score == b.score { return a.sessionDate < b.sessionDate }
            return a.score > b.score
        }.filter { sessions.insert($0.sessionID).inserted }
        // Dans le classement, un record historique est un effort antérieur
        // à tous les efforts mieux classés. Une égalité conserve le premier.
        var changes: [RunningEffort] = []
        var years = Set<Int>()
        var yearly: [RunningEffort] = []
        for result in ranked {
            if changes.last.map({ $0.sessionDate > result.sessionDate }) ?? true { changes.append(result) }
            if years.insert(calendar.component(.year, from: result.sessionDate)).inserted { yearly.append(result) }
        }
        history = changes
        annual = yearly.sorted { $0.sessionDate > $1.sessionDate }
    }
}
