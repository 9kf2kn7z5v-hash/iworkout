import Foundation

/// Type d'activité attendu par Strava, à partir du nom enregistré dans la séance.
public enum StravaSport {
    public static func name(for activity: String) -> String {
        let value = activity.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        let table: [(String, String)] = [
            ("marche", "Walk"), ("randonnee", "Hike"), ("cyclisme", "Ride"), ("velo", "Ride"), ("natation", "Swim"),
            ("elliptique", "Elliptical"), ("aviron", "Rowing"), ("yoga", "Yoga"), ("cross-training", "Crossfit"),
            ("renforcement", "WeightTraining"), ("musculation", "WeightTraining"), ("course", "Run")
        ]
        // « Activité » ou un sport inconnu : séance générique, jamais une course.
        return table.first { value.contains($0.0) }?.1 ?? "Workout"
    }
}
