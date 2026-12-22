import Foundation
import Testing
import iWorkoutShared

@Suite("Qualité GPS")
struct GPSQualityAssessorTests {

    private func make_points(count: Int, accuracy: Double) -> [GPSSample] {
        var points: [GPSSample] = []
        for index in 0..<count {
            let sample = GPSSample(
                timestamp: Date(timeIntervalSince1970: TimeInterval(index)),
                latitude: 48.0,
                longitude: 2.0,
                altitude: 0,
                horizontalAccuracy: accuracy,
                speedMs: 4
            )
            points.append(sample)
        }
        return points
    }

    @Test("Précision médiane ≤ 10 m sans coupure : excellente")
    func excellent() {
        let report = GPSQualityAssessor.assess(points: make_points(count: 10, accuracy: 8), rejectedCount: 0, gaps: [])
        #expect(report.level == .excellent)
        #expect(report.validPointCount == 10)
        #expect(report.interruptionCount == 0)
        #expect(report.longestGapSeconds == nil)
    }

    @Test("Précision médiane ≤ 20 m, coupure < 30 s : bonne")
    func good() {
        let report = GPSQualityAssessor.assess(points: make_points(count: 10, accuracy: 15), rejectedCount: 2, gaps: [12])
        #expect(report.level == .good)
        #expect(report.rejectedPointCount == 2)
        #expect(report.interruptionCount == 1)
        if let longest = report.longestGapSeconds {
            #expect(abs(longest - 12) < 0.001)
        }
    }

    @Test("Précision médiane ≤ 30 m : moyenne")
    func fair() {
        let report = GPSQualityAssessor.assess(points: make_points(count: 10, accuracy: 25), rejectedCount: 0, gaps: [])
        #expect(report.level == .fair)
    }

    @Test("Précision médiocre ou aucune donnée : faible")
    func poor() {
        let weak = GPSQualityAssessor.assess(points: make_points(count: 10, accuracy: 45), rejectedCount: 0, gaps: [])
        #expect(weak.level == .poor)

        let empty = GPSQualityAssessor.assess(points: [], rejectedCount: 3, gaps: [])
        #expect(empty.level == .poor)
        #expect(empty.meanAccuracy == nil)
        #expect(empty.validPointCount == 0)
    }

    @Test("Moyenne, médiane et pire précision calculées")
    func accuracy_stats() {
        var points: [GPSSample] = []
        let accuracies: [Double] = [5, 10, 20]
        for (index, accuracy) in accuracies.enumerated() {
            let sample = GPSSample(
                timestamp: Date(timeIntervalSince1970: TimeInterval(index)),
                latitude: 48.0,
                longitude: 2.0,
                altitude: 0,
                horizontalAccuracy: accuracy,
                speedMs: 4
            )
            points.append(sample)
        }
        let report = GPSQualityAssessor.assess(points: points, rejectedCount: 0, gaps: [])
        #expect(abs((report.meanAccuracy ?? 0) - 35.0 / 3.0) < 0.001)
        #expect(abs((report.medianAccuracy ?? 0) - 10) < 0.001)
        #expect(abs((report.worstAccuracy ?? 0) - 20) < 0.001)
    }
    @Test func invalid_accuracy_does_not_improve_quality() {
        let report = GPSQualityAssessor.assess(points: make_points(count: 4, accuracy: -1), rejectedCount: 0, gaps: [])
        #expect(report.meanAccuracy == nil)
        #expect(report.medianAccuracy == nil)
        #expect(report.level == .poor)
    }

}
