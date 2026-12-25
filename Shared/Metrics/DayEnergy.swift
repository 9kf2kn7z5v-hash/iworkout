import Foundation

/// Énergie restante dans la journée : la récupération du matin, qui se vide avec les heures
/// d'éveil et les séances.
///
/// ESTIMATION propre à iWorkout, toujours présentée comme telle. Seuls le point de départ, l'heure
/// du réveil et les séances sont mesurés. Trois points par heure d'éveil : une journée ordinaire de
/// seize heures en prend une cinquantaine. Une séance en prend douze quand elle égale la charge
/// quotidienne habituelle, en proportion ensuite, quarante au plus.
public struct DayEnergy: Codable, Equatable, Sendable {
    public struct Effort: Codable, Equatable, Sendable {
        public let end: Date
        public let points: Double
        public init(end: Date, points: Double) { self.end = end; self.points = points }
    }

    public static let pointsPerHour = 3.0
    public static let floor = 5.0

    public let morning: Int
    /// Nil si la dernière nuit n'a pas été mesurée : la barre ne baisse alors qu'avec les séances.
    public let wokeAt: Date?
    public let efforts: [Effort]
    public let measuredAt: Date?

    public init(morning: Int, wokeAt: Date?, efforts: [Effort], measuredAt: Date? = nil) {
        self.morning = morning
        self.wokeAt = wokeAt
        self.efforts = efforts.sorted { $0.end < $1.end }
        self.measuredAt = measuredAt
    }

    init?(_ digests: [SessionDigest], wellness: [WellnessDay], state: Readiness, load: TrainingLoad, now: Date, calendar: Calendar = .current,
          before: ([SessionDigest]) -> Int?) {
        guard let score = state.score else { return nil }
        let wake = wellness.compactMap(\.wokeAt).filter { $0 <= now }.max().flatMap { now.timeIntervalSince($0) < 20 * 3_600 ? $0 : nil }
        let start = wake ?? calendar.startOfDay(for: now)
        let today = digests.filter { $0.end > start && $0.end <= now }
        let usual = load.today?.fitness ?? 0
        self.init(morning: today.isEmpty ? score : before(digests.filter { $0.end <= start }) ?? score, wokeAt: wake,
                  efforts: today.compactMap { run in load.loads[run.id].map { Effort(end: run.end, points: Self.points(load: $0.value, usual: usual)) } },
                  measuredAt: wellness.compactMap(\.measuredAt).filter { $0 <= now }.max())
    }

    /// Points pris par une séance, rapportés à la charge quotidienne habituelle.
    public static func points(load: Double, usual: Double) -> Double {
        guard load.isFinite, load > 0 else { return 0 }
        return min(40, 12 * load / max(20, usual))
    }

    public func level(at date: Date) -> Double {
        let awake = wokeAt.map { max(0, date.timeIntervalSince($0) / 3_600) * Self.pointsPerHour } ?? 0
        let spent = efforts.reduce(0) { $0 + ($1.end <= date ? $1.points : 0) }
        return min(100, max(Self.floor, Double(morning) - awake - spent))
    }

    /// Courbe depuis le réveil, un point tous les quarts d'heure et de part et d'autre de chaque séance.
    public func curve(until end: Date) -> [MetricSample] {
        guard let start = wokeAt ?? efforts.first.map({ $0.end.addingTimeInterval(-3_600) }), end > start else { return [] }
        var dates = Array(stride(from: start, to: end, by: 900)) + [end]
        for effort in efforts where effort.end > start && effort.end < end { dates += [effort.end.addingTimeInterval(-1), effort.end] }
        return dates.sorted().map { MetricSample(timestamp: $0, value: level(at: $0)) }
    }
}
