import Foundation
import Testing
import iWorkoutShared

@Suite("Analyse de performance")
struct SessionResponseTests {
    private typealias Lab = SessionResponse
    private let noon = Date(timeIntervalSince1970: 1_755_086_400)
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func sample(_ start: Date, _ t: Int, _ amount: Double) -> MetricSample {
        MetricSample(timestamp: start.addingTimeInterval(Double(t)), value: amount)
    }

    private func run(day: Int, seconds: Int = 600, meters: Double = 2000, pulse: Double = 150) -> RunningSession {
        let start = noon.addingTimeInterval(-Double(day) * 86_400 - 3600)
        var s = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(Double(seconds)), sourceDevice: "test")
        s.activeDuration = Double(seconds)
        s.distanceMeters = meters
        s.avgHeartRate = pulse
        s.distanceSamples = (0...seconds).map { sample(start, $0, meters * Double($0) / Double(seconds)) }
        s.heartRateSamples = (0...seconds).map { sample(start, $0, pulse) }
        return s
    }

    @Test("Ratio vertical, fractions cardiaques, efficacité et changements")
    func mechanics() throws {
        var s = run(day: 0, seconds: 1200, meters: 4000)
        s.powerSamples = (0...1200).map { sample(s.startDate, $0, $0 < 600 ? 200 : 300) }
        s.strideLengthSamples = (0...1200).map { sample(s.startDate, $0, 1.2) }
        s.verticalOscillationCmSamples = (0...1200).map { sample(s.startDate, $0, 9.6) }
        let report = Lab.detail(s, settings: AppSettings(restingHeartRateBpm: 50, maxHeartRateBpm: 200))
        #expect(abs(try #require(report.verticalRatio) - 8) < 0.001)
        #expect(abs(try #require(report.metersPerBeat) - 4.0 / 3) < 0.001)
        #expect(abs(try #require(report.reservePercent) - 200.0 / 3) < 0.001)
        #expect(report.meanPower == 250)
        #expect(report.powerVariation == 20)
        #expect(report.changes.first { $0.unit == "W" }?.delta == 50)
        #expect(report.halves?.firstSeconds == 600)
        #expect(report.zones.first?.reached == 0)
        #expect(report.zones.first?.spent == 1200)
        #expect(abs(try #require(report.speedDecoupling)) < 0.001)
        #expect(abs(try #require(report.powerDecoupling) + 50) < 0.001)
    }

    @Test("Récupération avec fenêtres bornées et échantillons discontinus")
    func recovery() {
        let s = run(day: 1)
        let samples = [sample(s.endDate, 60, 130), sample(s.endDate, 70, 120), sample(s.endDate, 93, 110),
                       sample(s.endDate, 172, 90), sample(s.endDate, 179, 500)]
        #expect(Lab.recovery(session: s, after: samples) == [1: 25, 3: 60])
    }
}
