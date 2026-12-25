import Testing
@testable import iWorkoutShared

@Suite("Arbitrage des gestes sur les graphiques")
struct ChartGestureRulesTests {
    @Test("un glissement vertical ou diagonal laisse la page défiler")
    func vertical() {
        #expect(!ChartGestureRules.starts_exploration(velocityX: 0, velocityY: 900))
        #expect(!ChartGestureRules.starts_exploration(velocityX: 300, velocityY: -900))
        #expect(!ChartGestureRules.starts_exploration(velocityX: 500, velocityY: 500))
        #expect(!ChartGestureRules.starts_exploration(velocityX: 600, velocityY: 500))
        #expect(!ChartGestureRules.starts_exploration(velocityX: 0, velocityY: 0))
    }

    @Test("un glissement nettement horizontal explore la courbe dans les deux sens")
    func horizontal() {
        #expect(ChartGestureRules.starts_exploration(velocityX: 400, velocityY: 20))
        #expect(ChartGestureRules.starts_exploration(velocityX: -400, velocityY: -200))
    }

    @Test("dans un carrousel, le balayage vif change de page et le glissement posé explore")
    func carousel() {
        #expect(ChartGestureRules.starts_exploration_in_carousel(velocityX: 150, velocityY: 20))
        #expect(ChartGestureRules.starts_exploration_in_carousel(velocityX: -300, velocityY: 0))
        #expect(!ChartGestureRules.starts_exploration_in_carousel(velocityX: 900, velocityY: 10))
        #expect(!ChartGestureRules.starts_exploration_in_carousel(velocityX: -900, velocityY: 10))
        #expect(!ChartGestureRules.starts_exploration_in_carousel(velocityX: 40, velocityY: 200))
        #expect(!ChartGestureRules.starts_exploration_in_carousel(velocityX: .nan, velocityY: 0))
    }

    @Test("après un maintien, la première direction franche décide")
    func hold() {
        #expect(ChartGestureRules.resolve_hold(dx: 2, dy: -3) == .undecided)
        #expect(ChartGestureRules.resolve_hold(dx: 9, dy: 2) == .explore)
        #expect(ChartGestureRules.resolve_hold(dx: -9, dy: 4) == .explore)
        #expect(ChartGestureRules.resolve_hold(dx: 2, dy: 11) == .scroll)
        #expect(ChartGestureRules.resolve_hold(dx: 8, dy: 8) == .explore)
    }

    @Test("la direction est tranchée avant le seuil de défilement du système")
    func threshold() {
        #expect(ChartGestureRules.decisionDistance < 10)
        #expect(ChartGestureRules.resolve_hold(dx: .nan, dy: 20) == .undecided)
    }
}
