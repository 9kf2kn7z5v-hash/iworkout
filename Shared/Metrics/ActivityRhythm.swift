import Foundation

/// Rythme d'activité : les sept jours de la semaine en cours et les semaines actives d'affilée, tous sports confondus.
/// Une seule activité suffit à garder la série, et la semaine en cours ne la rompt pas tant qu'elle n'est pas finie.
public struct ActivityRhythm: Sendable, Equatable {
    public struct Day: Identifiable, Sendable, Equatable {
        public let date: Date
        public let count: Int
        public let isToday: Bool
        public let isFuture: Bool
        public var id: Date { date }
        public var isActive: Bool { count > 0 }
    }

    /// Du lundi au dimanche.
    public let days: [Day]
    /// Semaines actives d'affilée jusqu'à aujourd'hui.
    public let weeks: Int

    public var activeDays: Int { days.count(where: \.isActive) }
    public var start: Date? { days.first?.date }

    public init(_ dates: [Date], now: Date = Date(), calendar: Calendar = .current) {
        func monday(_ date: Date) -> Date {
            let day = calendar.startOfDay(for: date)
            return calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: day) + 5) % 7), to: day) ?? day
        }
        let today = calendar.startOfDay(for: now), week = monday(now)
        var counts: [Date: Int] = [:]
        // De la plus récente à la plus ancienne : la lecture s'arrête à la première semaine vide.
        let past = dates.filter { $0 <= now }.sorted(by: >)
        var streak = 0, expected = week, index = 0
        while index < past.count {
            let start = monday(past[index])
            if start == week {
                while index < past.count, past[index] >= week {
                    counts[calendar.startOfDay(for: past[index]), default: 0] += 1
                    index += 1
                }
                streak = 1
            } else {
                // Semaine en cours encore vide : la série continue depuis la précédente.
                if streak == 0, expected == week { expected = calendar.date(byAdding: .day, value: -7, to: week) ?? week }
                guard start == expected else { break }
                streak += 1
                while index < past.count, past[index] >= start { index += 1 }
            }
            expected = calendar.date(byAdding: .day, value: -7, to: start) ?? start
        }
        weeks = streak
        days = (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: week) ?? week
            return Day(date: date, count: counts[date] ?? 0, isToday: date == today, isFuture: date > today)
        }
    }
}
