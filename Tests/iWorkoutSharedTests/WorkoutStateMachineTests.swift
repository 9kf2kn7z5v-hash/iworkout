import Foundation
import Testing
import iWorkoutShared

@Suite("Machine à états de séance")
struct WorkoutStateMachineTests {

    @Test("Flux nominal complet")
    func nominal_flow() {
        #expect(WorkoutStateMachine.can_transition(from: .idle, to: .preparing))
        #expect(WorkoutStateMachine.can_transition(from: .preparing, to: .running))
        #expect(WorkoutStateMachine.can_transition(from: .running, to: .paused))
        #expect(WorkoutStateMachine.can_transition(from: .paused, to: .resuming))
        #expect(WorkoutStateMachine.can_transition(from: .resuming, to: .running))
        #expect(WorkoutStateMachine.can_transition(from: .running, to: .ending))
        #expect(WorkoutStateMachine.can_transition(from: .ending, to: .completed))
        #expect(WorkoutStateMachine.can_transition(from: .completed, to: .idle))
    }

    @Test("Pause directe depuis running et arrêt depuis paused")
    func pause_and_stop() {
        #expect(WorkoutStateMachine.can_transition(from: .running, to: .paused))
        #expect(WorkoutStateMachine.can_transition(from: .paused, to: .ending))
        #expect(WorkoutStateMachine.can_transition(from: .ending, to: .interrupted))
    }

    @Test("Transitions interdites")
    func forbidden_transitions() {
        #expect(!WorkoutStateMachine.can_transition(from: .idle, to: .running))
        #expect(!WorkoutStateMachine.can_transition(from: .idle, to: .paused))
        #expect(!WorkoutStateMachine.can_transition(from: .paused, to: .running))
        #expect(!WorkoutStateMachine.can_transition(from: .running, to: .completed))
        #expect(!WorkoutStateMachine.can_transition(from: .completed, to: .running))
        #expect(!WorkoutStateMachine.can_transition(from: .ending, to: .running))
    }

    @Test("Erreurs : tout état actif peut échouer, retour à l'idle ensuite")
    func error_paths() {
        let errorMessage = "erreur test"
        #expect(WorkoutStateMachine.can_transition(from: .preparing, to: .error(message: errorMessage)))
        #expect(WorkoutStateMachine.can_transition(from: .running, to: .error(message: errorMessage)))
        #expect(WorkoutStateMachine.can_transition(from: .resuming, to: .error(message: errorMessage)))
        #expect(WorkoutStateMachine.can_transition(from: .error(message: errorMessage), to: .idle))
        #expect(WorkoutStateMachine.can_transition(from: .interrupted, to: .error(message: errorMessage)))
    }

    @Test("Interruption depuis un état actif")
    func interruption() {
        #expect(WorkoutStateMachine.can_transition(from: .running, to: .interrupted))
        #expect(WorkoutStateMachine.can_transition(from: .paused, to: .interrupted))
        #expect(WorkoutStateMachine.can_transition(from: .interrupted, to: .idle))
    }
    @Test("Arrêt ou interruption pendant l'attente de confirmation de reprise")
    func resuming_can_stop() {
        #expect(WorkoutStateMachine.can_transition(from: .resuming, to: .ending))
        #expect(WorkoutStateMachine.can_transition(from: .resuming, to: .interrupted))
        #expect(WorkoutStateMachine.can_transition(from: .resuming, to: .paused))
    }
}

@Suite("Cap de la boussole")
struct CompassHeadingTests {
    @Test("Nord vrai d’abord, nord magnétique sinon, rien si la mesure n’est pas valide")
    func source() {
        #expect(HeadingTracker.degrees(true: 177, magnetic: 175, accuracy: 10) == 177)
        #expect(HeadingTracker.degrees(true: -1, magnetic: 175, accuracy: 10) == 175)
        #expect(HeadingTracker.degrees(true: 177, magnetic: 175, accuracy: -1) == nil)
        #expect(HeadingTracker.degrees(true: 360, magnetic: 0, accuracy: 5) == 0)
    }
}
