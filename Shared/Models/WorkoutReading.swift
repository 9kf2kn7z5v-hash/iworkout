import Foundation

/// Mesures d'une activité, lues indépendamment les unes des autres.
public enum WorkoutSection: String, CaseIterable, Codable, Sendable {
    case route, heart, distance, energy, speed, power, stride, contact, oscillation, steps, vo2max

    public var label: String {
        switch self {
        case .route: "le parcours"
        case .heart: "la fréquence cardiaque"
        case .distance: "la distance"
        case .energy: "l’énergie"
        case .speed: "la vitesse"
        case .power: "la puissance"
        case .stride: "la longueur de foulée"
        case .contact: "le temps de contact"
        case .oscillation: "l’oscillation verticale"
        case .steps: "les pas"
        case .vo2max: "le VO₂max"
        }
    }
}

/// État d'une lecture en cours ou terminée. Une section absente de `loaded` et de
/// `failed` est encore attendue ; une section lue mais vide n'a pas été mesurée.
public struct WorkoutReading: Codable, Sendable {
    public var workout: HealthWorkout
    public var loaded: Set<WorkoutSection>
    public var failed: Set<WorkoutSection>

    public init(workout: HealthWorkout, loaded: Set<WorkoutSection> = [], failed: Set<WorkoutSection> = []) {
        self.workout = workout
        self.loaded = loaded
        self.failed = failed
    }

    public var isComplete: Bool { loaded.union(failed).count == WorkoutSection.allCases.count }

    public func isPending(_ section: WorkoutSection) -> Bool {
        !loaded.contains(section) && !failed.contains(section)
    }
}
