import Foundation

/// Formats d'affichage partagés entre l'app iOS et l'app watchOS.
/// Sans état partagé (compatible Swift 6 strict) et indépendants de la locale système :
/// la virgule décimale française est appliquée explicitement.
public enum Formatters {

    /// Durée en "H:MM:SS" ou "MM:SS" selon la valeur.
    public static func duration_string(seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds.rounded() < Double(Int.max) else { return "--" }
        let total = Int(max(0, seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// Durée courte d'une graduation : « 45 min », « 2 h », « 1 h 30 ».
    public static func short_hours(_ hours: Double) -> String {
        guard hours.isFinite else { return "--" }
        let minutes = Int((max(0, hours) * 60).rounded())
        if minutes < 60 { return minutes == 0 ? "0" : "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    /// Graduations rondes pour une durée en heures, de zéro au maximum : jamais « 0,8 h ».
    public static func hour_ticks(max hours: Double) -> [Double] {
        guard hours.isFinite, hours > 0 else { return [0] }
        let steps = [1.0 / 12, 0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500]
        let step = steps.first { hours / $0 <= 4.5 } ?? (hours / 4).rounded(.up)
        return Array(stride(from: 0, through: hours + step * 0.001, by: step))
    }

    /// Décimales utiles pour que quatre graduations d'une étendue donnée ne se répètent pas.
    public static func axis_decimals(span: Double) -> Int { span <= 0.25 ? 2 : span <= 2.5 ? 1 : 0 }

    /// Date d'une séance dans une liste : « Aujourd'hui · 09:36 », « Hier · 09:36 »,
    /// « ven. 25 déc. · 09:36 », et l'année seulement pour les années passées.
    public static func session_date(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let french = Locale(identifier: "fr_FR")
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(french))
        if calendar.isDate(date, inSameDayAs: now) { return "Aujourd’hui · \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Hier · \(time)" }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let day = sameYear ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(french))
            : date.formatted(.dateTime.day().month(.abbreviated).year().locale(french))
        return "\(day) · \(time)"
    }

    /// Allure en "M'SS\"/km" (ex. 5'24"/km"), ou "M'SS\"/mi" en impérial.
    /// Renvoie "--" si valeur absente ou nulle. L'allure est une durée par distance,
    /// distincte de la vitesse (distance par durée).
    public static func pace_string(sec_per_km: Double?, unitSystem: UnitSystem = .metric) -> String {
        var result = "--"
        if let value = sec_per_km, value.isFinite, value > 0 {
            let secondsPerUnit: Double
            if unitSystem == .imperial {
                secondsPerUnit = UnitConversion.sec_per_mile(from_sec_per_km: value)
            } else {
                secondsPerUnit = value
            }
            let unitName = unitSystem == .imperial ? "mi" : "km"
            guard secondsPerUnit.isFinite, secondsPerUnit.rounded() < Double(Int.max) else { return "--" }
            let total = Int(secondsPerUnit.rounded())
            let minutes = total / 60
            let secs = total % 60
            result = String(format: "%d'%02d\"/\(unitName)", minutes, secs)
        }
        return result
    }

    /// Allure d'axe de graphique en "M'SS\"/km" ou "M'SS\"/mi" selon le système
    /// d'unités : la valeur transmise est déjà exprimée dans l'unité affichée
    /// (s/km en métrique, s/mi en impérial).
    public static func pace_tick_string(secondsPerUnit: Double, unitSystem: UnitSystem) -> String {
        let unitName = unitSystem == .imperial ? "mi" : "km"
        guard secondsPerUnit.isFinite, secondsPerUnit.rounded() < Double(Int.max) else { return "--" }
        let total = Int(max(0, secondsPerUnit.rounded()))
        let minutes = total / 60
        let secs = total % 60
        return String(format: "%d'%02d\"/\(unitName)", minutes, secs)
    }

    /// Distance en "X,X km" (mètres si < 1 km).
    public static func distance_string(meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "--" }
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let kilometers = meters / 1000.0
        return "\(decimal_string(kilometers, decimals: 1)) km"
    }

    /// Distance dans l'unité choisie par l'utilisateur.
    public static func distance_string(meters: Double, unitSystem: UnitSystem) -> String {
        unitSystem == .imperial ? distance_string_imperial(meters: meters) : distance_string(meters: meters)
    }

    /// Vitesse en "X,X km/h" (ou mph en impérial). Renvoie "--" si valeur absente.
    /// La vitesse est une distance par durée, distincte de l'allure (durée par distance).
    public static func speed_string(kmh: Double?, unitSystem: UnitSystem = .metric) -> String {
        var result = "--"
        if let value = kmh, value.isFinite, value >= 0 {
            let displayed: Double
            if unitSystem == .imperial {
                displayed = UnitConversion.mph(from_kmh: value)
            } else {
                displayed = value
            }
            let unitName = unitSystem == .imperial ? "mph" : "km/h"
            result = "\(decimal_string(displayed, decimals: 1)) \(unitName)"
        }
        return result
    }

    /// Distance en miles (préférence impériale), à partir de mètres.
    public static func distance_string_imperial(meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "--" }
        let miles = UnitConversion.miles(from_kilometers: meters / 1000.0)
        return "\(decimal_string(miles, decimals: 2)) mi"
    }

    /// Valeur décimale simple (ex. température, watts). Renvoie "--" si absente.
    public static func number_string(_ value: Double?, decimals: Int = 1) -> String {
        if let value = value, value.isFinite {
            return decimal_string(value, decimals: decimals)
        }
        return "--"
    }

    /// Nombre décimal avec virgule française (ex. "5,4"), sans dépendance de locale.
    private static func decimal_string(_ value: Double, decimals: Int) -> String {
        let format = "%.\(decimals)f"
        let raw = String(format: format, value)
        return raw.replacingOccurrences(of: ".", with: ",")
    }

    /// Nombre décimal à point (ex. "5.4"), pour les exports d'échange de données (CSV/GPX).
    public static func decimal_export(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }
}

/// « 1 séance », « 3 séances ».
public enum Plural {
    public static func text(_ count: Int, _ word: String) -> String { "\(count) \(word)\(abs(count) > 1 ? "s" : "")" }
}
