#if DEBUG
import Foundation

/// Nuits simulées pour les vérifications (builds Debug uniquement). Les valeurs suivent la
/// charge simulée : nuit plus courte et variabilité plus basse après les séances exigeantes.
public enum DemoWellness {
    public static func days(now: Date = Date(), count: Int = 120, calendar: Calendar = .current) -> [WellnessDay] {
        let today = calendar.startOfDay(for: now)
        let hard = Set(DemoTrainingHistory.plans().filter { $0.kind == .intervals || $0.kind == .tempo || $0.kind == .race || $0.kind == .long }.map(\.daysAgo))
        return (0..<count).reversed().compactMap { ago in
            guard let day = calendar.date(byAdding: .day, value: -ago, to: today) else { return nil }
            // Une nuit sans montre toutes les onze nuits : les trous doivent rester visibles.
            if ago % 11 == 7 { return WellnessDay(day: day, restingHeart: 53) }
            let wave = sin(Double(ago) * 1.7) + 0.6 * sin(Double(ago) * 0.61 + 1)
            let after = hard.contains(ago + 1) ? 1.0 : 0
            let sleep = (7.35 + 0.45 * wave - 0.35 * after) * 3_600
            var value = WellnessDay(day: day, sleepSeconds: sleep, deepSeconds: sleep * 0.16, remSeconds: sleep * 0.22, awakeSeconds: 1_100 + 300 * abs(wave),
                               hrv: 58 + 5 * wave - 6 * after, restingHeart: 52 - 0.8 * wave + 1.4 * after, nightHeart: 50 - 0.9 * wave + 2 * after,
                               respiratoryRate: 14.4 + 0.3 * wave, wristTemperature: 35.4 + 0.12 * wave)
            // Réveil trois heures avant la capture au plus tôt : la barre a toujours de quoi descendre.
            value.wokeAt = ago == 0 ? min(day.addingTimeInterval(7 * 3_600), now.addingTimeInterval(-3 * 3_600)) : day.addingTimeInterval(7 * 3_600)
            value.measuredAt = ago == 0 ? now.addingTimeInterval(-25 * 60) : day.addingTimeInterval(22 * 3_600)
            return value
        }
    }
}
#endif
