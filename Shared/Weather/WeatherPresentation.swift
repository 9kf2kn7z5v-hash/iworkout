import Foundation

/// Règles de présentation de la météo : une observation n'est JAMAIS présentée
/// comme actuelle au-delà d'un âge maximal ; au-delà, on affiche son ancienneté.
public enum WeatherPresentation {

    /// Âge maximal (secondes) pour présenter l'observation comme « maintenant ».
    public static let maxFreshAgeSeconds: TimeInterval = 15 * 60

    /// true si l'observation doit être présentée comme actuelle (pas encore périmée).
    public static func is_fresh(fetched_at: Date, now: Date, maxAgeSeconds: TimeInterval = maxFreshAgeSeconds) -> Bool {
        now.timeIntervalSince(fetched_at) <= maxAgeSeconds
    }

    /// Libellé d'ancienneté à afficher quand l'observation n'est plus fraîche
    /// (ex. « il y a 12 min »). Renvoie « maintenant » si elle est fraîche.
    public static func age_label(fetched_at: Date, now: Date, maxAgeSeconds: TimeInterval = maxFreshAgeSeconds) -> String {
        var result = tr("maintenant")
        if !is_fresh(fetched_at: fetched_at, now: now, maxAgeSeconds: maxAgeSeconds) {
            let ageMinutes = Int((max(0, now.timeIntervalSince(fetched_at)) / 60).rounded())
            result = tr("il y a \(ageMinutes) min")
        }
        return result
    }
}
