import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct VariabilityRangeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func placeFollowsTheBand() throws {
        let days = (0..<50).map { (day: now.addingTimeInterval(-Double($0) * 86_400), value: 60 + Double($0 % 5) * 3) }
        let usual = try #require(PersonalBaseline(days, now: now, logarithmic: true, floor: 0.05))
        #expect(abs(usual.place(usual.mean) - 0.5) < 0.001)
        #expect(usual.level(usual.mean) == .usual)
        #expect(usual.level(usual.band.lowerBound - 0.5) == .low && usual.level(usual.band.upperBound + 0.5) == .high)
        // Plus la valeur est haute, plus elle avance vers le vert, sans sortir de l'échelle.
        let places = stride(from: 5.0, through: 200, by: 5).map(usual.place)
        #expect(places == places.sorted() && places.first == 0 && places.last == 1)
        #expect(usual.place(0) == 0)
        #expect(abs(usual.place(usual.band.lowerBound) - 0.35) < 0.001 && abs(usual.place(usual.band.upperBound) - 0.65) < 0.001)
    }
}
