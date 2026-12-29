import Foundation
import Testing
import iWorkoutShared

@Suite("Périodes des statistiques")
struct StatsPeriodTests {
    @Test("La semaine part du lundi, même si le calendrier commence le dimanche", arguments: [21, 25, 27])
    func week(day: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        calendar.firstWeekday = 1
        func date(_ month: Int, _ day: Int, _ hour: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
        }
        let now = try date(12, day, 18)
        #expect(StatsPeriod.week.start(now, calendar) == (try date(12, 21)))
        #expect(StatsPeriod.lastDays.start(now, calendar) == (try date(12, day - 6)))
        #expect(StatsPeriod.month.start(now, calendar) == (try date(12, 1)))
        #expect(StatsPeriod.year.start(now, calendar) == (try date(1, 1)))
        // Douze mois affichés, le mois en cours compris.
        #expect(StatsPeriod.rolling.start(now, calendar) == (try date(1, 1)))
        let spring = try date(3, 15, 9)
        #expect(StatsPeriod.rolling.start(spring, calendar) == calendar.date(from: DateComponents(year: 2025, month: 4, day: 1)))
        #expect(RunVolume.buckets([], from: StatsPeriod.rolling.start(spring, calendar), until: spring, daily: StatsPeriod.rolling.daily, calendar: calendar).count == 12)
    }
}
