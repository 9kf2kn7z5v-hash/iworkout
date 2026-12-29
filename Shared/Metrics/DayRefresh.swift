import Foundation

/// Prochaine lecture du widget « Ma journée ». iOS accorde un nombre limité de lectures par jour :
/// elles sont gardées pour le réveil et la journée, pas pour la nuit où l'iPhone est verrouillé.
public enum DayRefresh {
    /// `isComplete` : la nuit terminée aujourd'hui est connue et Santé a répondu.
    public static func next(after now: Date, isComplete: Bool, calendar: Calendar = .current) -> Date {
        let hour = calendar.component(.hour, from: now), today = calendar.startOfDay(for: now)
        let minutes = switch hour {
        case 0..<5: 60.0
        case 5..<11 where !isComplete: 10.0
        default: 20.0
        }
        var next = now.addingTimeInterval(minutes * 60)
        // La lecture espacée de la nuit ne déborde pas sur l'heure du réveil.
        if hour < 5, let morning = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: today) { next = min(next, morning) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) { next = min(next, tomorrow.addingTimeInterval(30)) }
        return next
    }
}
