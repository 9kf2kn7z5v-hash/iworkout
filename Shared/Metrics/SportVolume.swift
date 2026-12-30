import Foundation

/// Volume d'un sport sur deux périodes comparées, l'ancienne d'abord.
public struct SportVolume: Identifiable, Sendable, Equatable {
    public enum Period: String, CaseIterable, Identifiable, Sendable {
        case week = "Semaine", month = "Mois", year = "Année", rolling = "12 mois"
        public var id: String { rawValue }
    }

    public struct Activity: Sendable, Equatable {
        public let sport: String
        public let date: Date
        public let seconds: Double
        public let meters: Double?
        public init(sport: String, date: Date, seconds: Double, meters: Double?) {
            self.sport = sport
            self.date = date
            self.seconds = seconds
            self.meters = meters
        }
    }

    public struct Bucket: Identifiable, Sendable, Equatable {
        public let id: Int
        public let label: String
        public var previous = 0.0
        public var current = 0.0
    }

    public let sport: String
    /// Mètres si le sport en mesure, secondes sinon.
    public let usesDistance: Bool
    public let buckets: [Bucket]
    public let previousSeconds: Double
    public let currentSeconds: Double
    /// Période précédente arrêtée au même avancement que l'actuelle.
    public let previousToDate: Double
    public var id: String { sport }
    public var previous: Double { buckets.reduce(0) { $0 + $1.previous } }
    public var current: Double { buckets.reduce(0) { $0 + $1.current } }

    public struct Span: Sendable {
        public let previous: [DateInterval]
        public let current: [DateInterval]
        public let labels: [String]
        public let previousName: String
        public let currentName: String
    }

    public static func span(_ period: Period, now: Date, calendar: Calendar = .current) -> Span {
        func add(_ component: Calendar.Component, _ value: Int, _ date: Date) -> Date { calendar.date(byAdding: component, value: value, to: date) ?? date }
        func cut(_ start: Date, _ component: Calendar.Component, _ count: Int) -> [DateInterval] {
            (0..<count).map { DateInterval(start: add(component, $0, start), end: add(component, $0 + 1, start)) }
        }
        func month(_ date: Date) -> String { date.formatted(.dateTime.locale(.app).month(.narrow)) }
        let year = calendar.dateInterval(of: .year, for: now)?.start ?? now, thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? now
        switch period {
        case .week:
            let today = calendar.startOfDay(for: now), start = add(.day, -((calendar.component(.weekday, from: today) + 5) % 7), today)
            let days = cut(start, .day, 7)
            return Span(previous: cut(add(.day, -7, start), .day, 7), current: days, labels: days.map { $0.start.formatted(.dateTime.locale(.app).weekday(.abbreviated)) },
                        previousName: tr("Semaine précédente"), currentName: tr("Cette semaine"))
        case .month:
            // Un mois plus court laisse ses derniers jours vides, sans déborder sur le suivant.
            let former = add(.month, -1, thisMonth), next = add(.month, 1, thisMonth)
            func days(_ start: Date, _ end: Date) -> [DateInterval] {
                cut(start, .day, 31).map { $0.start < end ? $0 : DateInterval(start: end, duration: 0) }
            }
            return Span(previous: days(former, thisMonth), current: days(thisMonth, next), labels: (1...31).map(String.init),
                        previousName: tr("Mois précédent"), currentName: tr("Ce mois"))
        case .year:
            let months = cut(year, .month, 12), number = calendar.component(.year, from: now)
            return Span(previous: cut(add(.year, -1, year), .month, 12), current: months, labels: months.map { month($0.start) },
                        previousName: String(number - 1), currentName: String(number))
        case .rolling:
            let start = add(.month, -11, thisMonth), months = cut(start, .month, 12)
            return Span(previous: cut(add(.month, -12, start), .month, 12), current: months, labels: months.map { month($0.start) },
                        previousName: tr("12 mois précédents"), currentName: tr("12 derniers mois"))
        }
    }

    /// Course dehors, sur tapis ou importée : un seul sport. De même pour la marche.
    public static func family(_ sport: String) -> String {
        let value = sport.lowercased()
        if value.contains("course"), !value.contains("orientation"), !value.contains("fauteuil") { return "Course à pied" }
        return value.contains("marche") ? "Marche" : sport
    }

    /// Sports pratiqués sur l'une des deux périodes, du plus au moins de temps passé sur la période en cours, puis sur la précédente.
    public static func compute(_ activities: [Activity], period: Period, now: Date = Date(), calendar: Calendar = .current) -> [SportVolume] {
        let span = span(period, now: now, calendar: calendar)
        guard let start = span.previous.first?.start, let middle = span.current.first?.start else { return [] }
        let elapsed = now.timeIntervalSince(middle)
        let recent = activities.filter { $0.date >= start && $0.date <= now && $0.seconds.isFinite && $0.seconds >= 0 }
        return Dictionary(grouping: recent) { family($0.sport) }.map { sport, items in
            let usesDistance = items.contains { ($0.meters ?? 0) > 0 }
            var buckets = span.labels.enumerated().map { Bucket(id: $0.offset, label: $0.element) }
            var before = 0.0, seconds = (0.0, 0.0)
            for item in items {
                let value = usesDistance ? item.meters.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0 : item.seconds
                let isCurrent = item.date >= middle, spans = isCurrent ? span.current : span.previous
                guard let index = spans.firstIndex(where: { $0.start <= item.date && item.date < $0.end }) else { continue }
                if isCurrent {
                    buckets[index].current += value
                    seconds.1 += item.seconds
                } else {
                    buckets[index].previous += value
                    seconds.0 += item.seconds
                    if item.date.timeIntervalSince(start) <= elapsed { before += value }
                }
            }
            return SportVolume(sport: sport, usesDistance: usesDistance, buckets: buckets, previousSeconds: seconds.0, currentSeconds: seconds.1, previousToDate: before)
        }
        .sorted { a, b in
            let left = (a.currentSeconds, a.previousSeconds), right = (b.currentSeconds, b.previousSeconds)
            return left == right ? a.sport < b.sport : left > right
        }
    }
}
