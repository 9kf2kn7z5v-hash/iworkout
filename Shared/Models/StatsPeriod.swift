import Foundation

/// Périodes de l'onglet Statistiques, toutes terminées à l'instant présent.
public enum StatsPeriod: String, CaseIterable, Identifiable, Sendable {
    case lastDays = "7 jours", week = "Semaine", month = "Mois", year = "Année"
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lastDays: "7 derniers jours"
        case .week: "Cette semaine, depuis lundi"
        case .month: "Ce mois-ci"
        case .year: "Depuis le 1er janvier"
        }
    }

    /// La semaine commence le lundi, quel que soit le réglage de l'iPhone.
    public func start(_ now: Date, _ calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        switch self {
        case .lastDays: return back(6)
        case .week: return back((calendar.component(.weekday, from: today) + 5) % 7)
        case .month: return calendar.dateInterval(of: .month, for: now)?.start ?? today
        case .year: return calendar.dateInterval(of: .year, for: now)?.start ?? today
        }
    }

    /// Un relevé par jour, ou par mois pour l'année.
    public var daily: Bool { self != .year }
}
