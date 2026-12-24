import Foundation

/// Séries de charge cardiaque lissée. Les valeurs sont des EMA de TRIMP, et ne
/// sont pas des CTL/ATL TrainingPeaks ni un score de disponibilité.
public struct TrainingLoadTrend: Sendable {
    public struct Point: Identifiable, Sendable {
        public let date: Date
        public let acute: Double
        public let chronic: Double
        public var id: Date { date }

        public init(date: Date, acute: Double, chronic: Double) {
            self.date = date
            self.acute = acute
            self.chronic = chronic
        }
    }

    public let points: [Point]
    public let completeDays: Int
    public let totalDays: Int

    public init(points: [Point], completeDays: Int, totalDays: Int) {
        self.points = points
        self.completeDays = completeDays
        self.totalDays = totalDays
    }

    /// Lisse le TRIMP journalier avec EMA à constantes 7 et 42 jours.
    /// Les jours sans course valent zéro; toute course sans TRIMP exploitable
    /// marque la journée incomplète. Les valeurs de charge restent affichables,
    /// mais l’interface doit alors signaler la couverture partielle.
    public static func compute(
        sessions: [RunningSession],
        settings: AppSettings,
        endingAt endDate: Date,
        days: Int = 42
    ) -> TrainingLoadTrend {
        let dayCount = max(1, days)
        let calendar = Calendar(identifier: .gregorian)
        let endDay = calendar.startOfDay(for: endDate)
        let firstDay = calendar.date(byAdding: .day, value: -(dayCount - 1), to: endDay) ?? endDay
        var dailyLoad: [Date: Double] = [:]
        var incompleteDays = Set<Date>()

        for session in sessions where session.startDate >= firstDay && session.startDate < endDay.addingTimeInterval(86400) {
            let day = calendar.startOfDay(for: session.startDate)
            let input = TrimpCalculator.Input(
                heartRateSamples: session.heartRateSamples,
                zones: session.heartRateZones,
                restingHeartRateBpm: Double(settings.restingHeartRateBpm),
                maxHeartRateBpm: Double(settings.maxHeartRateBpm),
                gender: settings.trimpGender,
                activeDuration: session.activeDuration,
                distanceMeters: session.distanceMeters,
                pauses: session.pauses,
                startDate: session.startDate,
                endDate: session.endDate
            )
            if let report = TrimpCalculator.compute(input),
               let covered = report.trace.coveredSeconds,
               session.activeDuration > 0,
               covered / session.activeDuration >= 0.8 {
                dailyLoad[day, default: 0] += report.totalTrimp
            } else {
                incompleteDays.insert(day)
            }
        }

        let acuteAlpha = 1.0 - exp(-1.0 / 7.0)
        let chronicAlpha = 1.0 - exp(-1.0 / 42.0)
        var acute = 0.0
        var chronic = 0.0
        var points: [Point] = []
        var completeDays = 0
        for offset in 0..<dayCount {
            let day = calendar.date(byAdding: .day, value: offset, to: firstDay) ?? firstDay
            let load = dailyLoad[day] ?? 0
            acute += acuteAlpha * (load - acute)
            chronic += chronicAlpha * (load - chronic)
            if !incompleteDays.contains(day) { completeDays += 1 }
            points.append(Point(date: day, acute: acute, chronic: chronic))
        }
        return TrainingLoadTrend(points: points, completeDays: completeDays, totalDays: dayCount)
    }
}
