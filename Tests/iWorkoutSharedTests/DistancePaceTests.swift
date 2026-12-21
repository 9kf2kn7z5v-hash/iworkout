import Foundation
import Testing
import iWorkoutShared

@Suite("Allure sur distance mesurée")
struct DistancePaceTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample(_ seconds: Double, _ meters: Double) -> MetricSample {
        MetricSample(timestamp: start.addingTimeInterval(seconds), value: meters)
    }

    @Test("Allure 5:32/km indépendante de la vitesse GPS")
    func constantPace() {
        let series = (0...10).map { sample(Double($0) * 33.2, Double($0) * 100) }
        let paces = TrackSeries.distance_pace_samples(series)
        #expect(paces.count == 10)
        #expect(paces.allSatisfy { abs($0.value - 332) < 0.001 })
    }

    @Test("Doublons, valeurs invalides, recul et interruption")
    func invalidAndGaps() {
        let paces = TrackSeries.distance_pace_samples([
            sample(0, 0), sample(0, 0), sample(10, .nan),
            sample(30, 90), sample(200, 900), sample(230, 990),
            sample(240, 1), sample(270, 91)
        ])
        #expect(paces.count == 3)
        #expect(paces.allSatisfy { abs($0.value - 1000.0 / 3) < 0.001 })
        #expect(TrackSeries.distance_pace_samples([]).isEmpty)
    }

    @Test("Cadence impossible écartée")
    func invalidCadence() {
        let steps = [sample(0, 0), sample(60, 900)]
        #expect(SampleSeriesMath.cadence_series_windowed(steps, sessionStart: start).isEmpty)
    }
}
