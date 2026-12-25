#if os(iOS)
import ActivityKit
import Foundation

/// Uniquement les valeurs acceptées pour l'écran verrouillé. Aucun point
/// géographique, nom de séance ou relevé cardio ne sort de l'application.
struct RunLiveAttributes: ActivityAttributes {
    let runID: UUID
    struct ContentState: Codable, Hashable {
        let sampleDate: Date
        let elapsed: String
        let distance: String
        let pace: String?
        let paused: Bool
    }
}
#endif
