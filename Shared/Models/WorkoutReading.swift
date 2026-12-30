import Foundation

/// Mesures d'une activité, lues indépendamment les unes des autres.
public enum WorkoutSection: String, CaseIterable, Codable, Sendable {
    case route, heart, distance, energy, speed, power, stride, contact, oscillation, steps, vo2max

    public var label: String {
        switch self {
        case .route: tr("le parcours")
        case .heart: tr("la fréquence cardiaque")
        case .distance: tr("la distance")
        case .energy: tr("l’énergie")
        case .speed: tr("la vitesse")
        case .power: tr("la puissance")
        case .stride: tr("la longueur de foulée")
        case .contact: tr("le temps de contact")
        case .oscillation: tr("l’oscillation verticale")
        case .steps: tr("les pas")
        case .vo2max: tr("le VO₂max")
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
