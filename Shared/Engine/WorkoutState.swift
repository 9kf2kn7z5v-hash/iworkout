import Foundation

/// États du cycle de vie d'une séance de course.
public enum WorkoutState: Equatable, Sendable {
    case idle
    case preparing
    case running
    case paused
    case resuming
    case ending
    case completed
    case interrupted
    case error(message: String)

    public var is_active: Bool {
        switch self {
        case .running, .paused, .resuming:
            return true
        default:
            return false
        }
    }
}

/// Erreurs du moteur de séance.
public enum WorkoutError: Error, Sendable {
    case notStarted
    case alreadyActive
    case healthUnavailable
    case authorizationDenied
    case collectionFailed
    case sessionFailed(String)
}

/// Table des transitions autorisées de la machine à états.
/// Logique pure, indépendante des vues et de HealthKit : unit-testable.
public enum WorkoutStateMachine {

    public static func can_transition(from: WorkoutState, to: WorkoutState) -> Bool {
        switch from {
        case .idle:
            return to == .preparing
        case .preparing:
            if to == .running || to.is_error {
                return true
            }
            return false
        case .running:
            if to == .paused || to == .ending || to == .interrupted || to.is_error {
                return true
            }
            return false
        case .paused:
            if to == .resuming || to == .ending || to == .interrupted || to.is_error {
                return true
            }
            return false
        case .resuming:
            if to == .running || to == .paused || to == .ending || to == .interrupted || to.is_error {
                return true
            }
            return false
        case .ending:
            if to == .completed || to == .interrupted || to.is_error {
                return true
            }
            return false
        case .completed, .interrupted:
            if to == .idle || to.is_error {
                return true
            }
            return false
        case .error:
            return to == .idle
        }
    }
}

private extension WorkoutState {
    var is_error: Bool {
        if case .error = self {
            return true
        }
        return false
    }
}
