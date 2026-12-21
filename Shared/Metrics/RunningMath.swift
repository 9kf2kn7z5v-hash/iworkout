import Foundation

/// Fonctions mathématiques pures du domaine course à pied.
/// Toutes les formules sont documentées et unit-testées ; aucune dépendance système.
public enum RunningMath {

    /// Distance orthodromique entre deux positions (formule de Haversine), en mètres.
    public static func haversine_meters(
        from_lat fromLatitude: Double,
        from_lon fromLongitude: Double,
        to_lat toLatitude: Double,
        to_lon toLongitude: Double
    ) -> Double {
        let earthRadiusMeters = 6371000.0
        let latDelta = degrees_to_radians(toLatitude - fromLatitude)
        let lonDelta = degrees_to_radians(toLongitude - fromLongitude)
        let latFrom = degrees_to_radians(fromLatitude)
        let latTo = degrees_to_radians(toLatitude)
        let a = sin(latDelta / 2) * sin(latDelta / 2)
            + cos(latFrom) * cos(latTo) * sin(lonDelta / 2) * sin(lonDelta / 2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadiusMeters * c
    }

    /// Allure en s/km = temps actif (s) / distance (km).
    /// Renvoie nil si la distance est nulle ou négative (division par zéro interdite).
    public static func pace_sec_per_km(active_seconds seconds: Double, distance_meters meters: Double) -> Double? {
        if meters <= 0 || seconds < 0 {
            return nil
        }
        let kilometers = meters / 1000.0
        if kilometers <= 0 {
            return nil
        }
        return seconds / kilometers
    }

    /// Vitesse en km/h = distance (km) / temps (h).
    /// Renvoie nil si le temps est nul ou négatif.
    public static func speed_kmh(distance_meters meters: Double, seconds: Double) -> Double? {
        if seconds <= 0 || meters < 0 {
            return nil
        }
        let kilometers = meters / 1000.0
        let hours = seconds / 3600.0
        return kilometers / hours
    }

    /// Temps actif = durée totale − somme des pauses, borné à zéro.
    public static func active_duration(start: Date, end: Date, pauses: [PauseInterval]) -> TimeInterval {
        let total = max(0, end.timeIntervalSince(start))
        var paused: TimeInterval = 0
        for pause in pauses {
            paused += pause.duration
        }
        return max(0, total - paused)
    }

    /// Moyenne simple d'une liste de valeurs (nil si liste vide).
    public static func mean(_ values: [Double]) -> Double? {
        if values.isEmpty {
            return nil
        }
        var total = 0.0
        for value in values {
            total += value
        }
        return total / Double(values.count)
    }

    /// Médiane d'une liste de valeurs (nil si liste vide).
    public static func median(_ values: [Double]) -> Double? {
        if values.isEmpty {
            return nil
        }
        let sorted = values.sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        }
        let lowerIndex = count / 2 - 1
        let upperIndex = count / 2
        return (sorted[lowerIndex] + sorted[upperIndex]) / 2.0
    }

    private static func degrees_to_radians(_ degrees: Double) -> Double {
        degrees * .pi / 180.0
    }
}

/// Conversions de directions angulaires pour la boussole et le vent.
public enum WindMath {

    /// Ramène un angle en degrés dans l'intervalle [0, 360).
    public static func normalized_degrees(_ degrees: Double) -> Double {
        var result = degrees.truncatingRemainder(dividingBy: 360.0)
        if result < 0 {
            result += 360.0
        }
        return result
    }

    /// Direction de DÉPLACEMENT du vent (sens où il souffle) à partir de la
    /// direction de PROVENANCE fournie par WeatherKit : provenance + 180°.
    public static func travel_direction(from_degrees: Double) -> Double {
        normalized_degrees(from_degrees + 180.0)
    }

    /// Vitesse en km/h depuis m/s.
    public static func kmh(from_ms metersPerSecond: Double) -> Double {
        metersPerSecond * 3.6
    }

    /// Point de la rose des vents (16 points) pour un angle horaire en degrés.
    public static func cardinal_name(_ degrees: Double) -> String {
        let names = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSO", "SO", "OSO", "O", "ONO", "NO", "NNO"]
        let index = Int((normalized_degrees(degrees) / 22.5).rounded()) % 16
        return names[index]
    }
}
