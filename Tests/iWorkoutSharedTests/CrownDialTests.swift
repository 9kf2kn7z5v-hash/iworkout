import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct CrownDialTests {
    @Test func eachNotchMovesByOneKilo() {
        #expect(CrownDial.turn(50, steps: 1) == 51)
        #expect(CrownDial.turn(50, steps: -1) == 49)
        #expect(CrownDial.turn(50, steps: 6) == 56)
        #expect(CrownDial.turn(50, steps: 0) == 50)
    }

    @Test func halfKiloJoinsTheNextWholeKilo() {
        #expect(CrownDial.turn(52.5, steps: 1) == 53)
        #expect(CrownDial.turn(52.5, steps: -1) == 52)
        #expect(CrownDial.turn(52.5, steps: 0) == 52.5)
    }

    @Test func staysWithinLimits() {
        #expect(CrownDial.turn(1, steps: -4) == 0)
        #expect(CrownDial.turn(399, steps: 5) == 400)
    }
}
