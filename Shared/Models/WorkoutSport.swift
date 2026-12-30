import Foundation

/// Exercices que la montre enregistre.
public enum WorkoutSport: String, Codable, CaseIterable, Sendable {
    case run, treadmill, walk, strength

    /// Nom enregistré dans la séance : le même que celui des activités lues dans Santé.
    public var activityName: String {
        switch self {
        case .run, .treadmill: "Course à pied"
        case .walk: "Marche"
        case .strength: "Renforcement musculaire"
        }
    }

    /// Sport d'une séance enregistrée ; nil si la montre ne sait pas l'enregistrer.
    public init?(session: RunningSession) {
        let name = session.activityTypeName.lowercased()
        if SessionDigest.is_run(name) {
            let place = session.locationTypeName.lowercased()
            self = place.contains("intérieur") || place.contains("tapis") ? .treadmill : .run
        } else if name.hasPrefix("marche") { self = .walk
        } else if RunningSession.is_strength(name) { self = .strength
        } else { return nil }
    }

    public var title: String {
        switch self {
        case .run: tr("Course en extérieur")
        case .treadmill: tr("Course sur tapis")
        case .walk: tr("Marche en extérieur")
        case .strength: tr("Musculation")
        }
    }

    public var symbol: String {
        switch self {
        case .run: "figure.run"
        case .treadmill: "figure.run.treadmill"
        case .walk: "figure.walk"
        case .strength: "figure.strengthtraining.traditional"
        }
    }

    public var isRun: Bool { self == .run || self == .treadmill }
    /// GPS, boussole et météo n'ont de sens que dehors.
    public var isOutdoor: Bool { self == .run || self == .walk }
    public var hasDistance: Bool { self != .strength }
}
