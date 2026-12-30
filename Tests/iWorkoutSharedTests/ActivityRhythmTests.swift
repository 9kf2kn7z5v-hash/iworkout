import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Rythme de la semaine")
struct ActivityRhythmTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Mercredi 30 décembre 2026.
    private var now: Date { date(2026, 12, 30, 18) }

    @Test("Sans activité, la semaine reste entière et la série à zéro")
    func no_activity() {
        let rhythm = ActivityRhythm([], now: now, calendar: calendar)
        #expect(rhythm.weeks == 0)
        #expect(rhythm.activeDays == 0)
        #expect(rhythm.days.count == 7)
        #expect(rhythm.start == date(2026, 12, 28, 0))
        #expect(rhythm.days.map(\.isFuture) == [false, false, false, true, true, true, true])
        #expect(rhythm.days.firstIndex(where: \.isToday) == 2)
    }

    @Test("Jours actifs et semaines d’affilée")
    func week_counts_days_and_streak() {
        let rhythm = ActivityRhythm([date(2026, 12, 28, 7), date(2026, 12, 28, 19), date(2026, 12, 30, 8), date(2026, 12, 27, 23), date(2026, 12, 14, 0)],
                                    now: now, calendar: calendar)
        #expect(rhythm.days.map(\.count) == [2, 0, 1, 0, 0, 0, 0])
        #expect(rhythm.activeDays == 2)
        #expect(rhythm.weeks == 3)
    }

    @Test("Un lundi matin, la série de la semaine passée n’est pas perdue")
    func empty_current_week_keeps_the_streak() {
        #expect(ActivityRhythm([date(2026, 12, 22), date(2026, 12, 15)], now: now, calendar: calendar).weeks == 2)
    }

    @Test("Une semaine vide arrête la série")
    func gap_ends_the_streak() {
        #expect(ActivityRhythm([date(2026, 12, 29), date(2026, 12, 15)], now: now, calendar: calendar).weeks == 1)
        #expect(ActivityRhythm([date(2026, 12, 15)], now: now, calendar: calendar).weeks == 0)
    }

    @Test("Changement d’heure et activité datée du futur")
    func time_change_and_future_dates() {
        let autumn = date(2026, 10, 28)
        #expect(ActivityRhythm([date(2026, 10, 26, 0), date(2026, 10, 25, 23), date(2026, 10, 12, 0), date(2026, 11, 2)], now: autumn, calendar: calendar).weeks == 3)
    }

    /// Dix ans d'historique, sur le fil d'affichage : le calcul doit rester imperceptible.
    @Test("Un long historique se calcule sans attente")
    func long_history_is_instant() {
        let dates = (0..<4_000).map { now.addingTimeInterval(-Double($0) * 80_000) }, start = Date()
        #expect(ActivityRhythm(dates, now: now, calendar: calendar).weeks > 500)
        #expect(Date().timeIntervalSince(start) < 0.25)
    }
}
