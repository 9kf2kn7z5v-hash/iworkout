import Foundation

/// Niveau de stress estimé à partir de la variabilité cardiaque.
///
/// ESTIMATION propre à iWorkout, sans valeur médicale. Santé ne mesure pas le stress. Chaque relevé
/// SDNN est comparé aux relevés des 30 jours précédents de la personne, sur une échelle
/// logarithmique : 40 à son habitude, 25 points de plus par écart type en dessous. Les relevés pris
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
    public var word: String { level < 30 ? "Bas" : level < 55 ? "Habituel" : level < 75 ? "Élevé" : "Très élevé" }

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
        let source = past.map { log($0.value) }
        let mean = source.reduce(0, +) / Double(source.count), spread = max(0.1, SessionRecords.standard_deviation(source))
        readings = recent.map { Reading(date: $0.timestamp, score: min(100, max(0, Self.usual + 25 * (mean - log($0.value)) / spread))) }
        level = RunningMath.median(readings.suffix(3).map(\.score)) ?? Self.usual
    }
}
