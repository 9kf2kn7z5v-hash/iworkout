import Foundation

/// Présentation des types d'activité importés de Santé : icône SF Symbol
/// choisie par mot-clé du nom localisé du type (partagée liste et détail).
enum ActivityTypePresentation {

    /// Icône par mot-clé du nom localisé du type d'activité.
    static func icon(for typeName: String) -> String {
        let name = typeName.lowercased()
        var icon = "figure.mixed.cardio"
        if name.contains("course") || name.contains("running") {
            icon = "figure.run"
        } else if name.contains("marche") || name.contains("walking") {
            icon = "figure.walk"
        } else if name.contains("cyclis") || name.contains("cycling") {
            icon = "figure.outdoor.cycle"
        } else if name.contains("nata") || name.contains("swim") {
            icon = "figure.pool.swim"
        } else if name.contains("randonnée") || name.contains("hik") {
            icon = "figure.hiking"
        } else if name.contains("force") || name.contains("muscu") || name.contains("strength") {
            icon = "dumbbell"
        } else if name.contains("yoga") {
            icon = "figure.yoga"
        }
        return icon
    }
}
