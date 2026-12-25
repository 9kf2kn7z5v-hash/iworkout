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

    public var title: String {
        switch self {
        case .run: "Course en extérieur"
        case .treadmill: "Course sur tapis"
        case .walk: "Marche en extérieur"
        case .strength: "Musculation"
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
