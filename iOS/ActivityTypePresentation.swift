import Foundation

/// Icône d'un type d'activité, d'après son nom.
enum ActivityTypePresentation {
    private static let icons: [(words: [String], symbol: String)] = [
        (["course", "running"], "figure.run"),
        (["marche", "walking"], "figure.walk"),
        (["cyclis", "cycling"], "figure.outdoor.cycle"),
        (["nata", "swim"], "figure.pool.swim"),
        (["randonnée", "hik"], "figure.hiking"),
        (["renforcement", "force", "muscu", "strength"], "dumbbell"),
        (["yoga"], "figure.yoga")
    ]

    static func icon(for typeName: String) -> String {
        let name = typeName.lowercased()
        return icons.first { $0.words.contains(where: name.contains) }?.symbol ?? "figure.mixed.cardio"
    }
}
