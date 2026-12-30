import Foundation

/// Niveau de stress estimé à partir de la variabilité cardiaque.
///
/// ESTIMATION propre à iWorkout, sans valeur médicale. Santé ne mesure pas le stress. Chaque relevé
/// SDNN est comparé aux relevés des 30 jours précédents de la personne, sur une échelle
/// logarithmique : 40 à son habitude, 25 points de plus par écart type en dessous. La variabilité
/// suit un rythme quotidien, haute la nuit et basse le jour : l'habitude est donc prise autour de la
/// même heure (à 3 h près) dès qu'il y a assez de relevés, sinon sur toute la journée. Les relevés pris
/// pendant une séance ou dans l'heure qui suit sont écartés : l'effort les fait baisser.
public struct StressEstimate: Codable, Equatable, Sendable {
    public struct Reading: Codable, Equatable, Sendable {
        public let date: Date
        /// 0 à 100.
        public let score: Double
    }

    public static let usual = 40.0
    static let minimumReadings = 20, minimumDays = 7

    /// Relevés des douze dernières heures, du plus ancien au plus récent.
    public let readings: [Reading]
    /// Médiane des trois derniers relevés : un seul est trop variable.
    public let level: Double

    public var latest: Date { readings[readings.count - 1].date }
    public var word: String { level < 30 ? tr("Bas") : level < 55 ? tr("Habituel") : level < 75 ? tr("Élevé") : tr("Très élevé") }

    public init?(hrv: [MetricSample], efforts: [DateInterval] = [], now: Date, calendar: Calendar = .current) {
        let usable = hrv.filter { sample in
            sample.value.isFinite && sample.value > 0 && sample.timestamp <= now
                && !efforts.contains { sample.timestamp >= $0.start && sample.timestamp <= $0.end.addingTimeInterval(3_600) }
        }.sorted { $0.timestamp < $1.timestamp }
        let edge = now.addingTimeInterval(-12 * 3_600)
        let recent = usable.filter { $0.timestamp > edge }
        let past = usable.filter { $0.timestamp <= edge && $0.timestamp > now.addingTimeInterval(-30 * 86_400) }
        guard !recent.isEmpty, past.count >= Self.minimumReadings,
              Set(past.map { calendar.startOfDay(for: $0.timestamp) }).count >= Self.minimumDays else { return nil }
        func habit(_ samples: [MetricSample]) -> (mean: Double, spread: Double) {
            let source = samples.map { log($0.value) }
            return (source.reduce(0, +) / Double(source.count), max(0.1, SessionRecords.standard_deviation(source)))
        }
        func clock(_ date: Date) -> Double { date.timeIntervalSince(calendar.startOfDay(for: date)) }
        let whole = habit(past), clocks = past.map { clock($0.timestamp) }
        readings = recent.map { reading in
            let time = clock(reading.timestamp)
            let near = zip(past, clocks).filter { _, other in
                let gap = abs(other - time)
                return min(gap, 86_400 - gap) <= 3 * 3_600
            }.map(\.0)
            let known = near.count >= Self.minimumReadings && Set(near.map { calendar.startOfDay(for: $0.timestamp) }).count >= Self.minimumDays
            let usual = known ? habit(near) : whole
            return Reading(date: reading.timestamp, score: min(100, max(0, Self.usual + 25 * (usual.mean - log(reading.value)) / usual.spread)))
        }
        level = RunningMath.median(readings.suffix(3).map(\.score)) ?? Self.usual
    }
}
