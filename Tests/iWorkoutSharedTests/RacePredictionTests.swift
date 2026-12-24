import XCTest
@testable import iWorkoutShared

final class RacePredictionTests: XCTestCase {
    func test_riegel_projection_uses_nearest_lower_valid_distance() {
        let records = [
            SessionRecords.StandardTime(distanceMeters: 5000, seconds: 1500, isInterpolated: false),
            SessionRecords.StandardTime(distanceMeters: 10000, seconds: 3150, isInterpolated: true)
        ]
        let result = RacePrediction.estimate(from: records)
        let tenK = result.first { $0.targetMeters == 10000 }
        let half = result.first { $0.targetMeters == 21097.5 }
        XCTAssertNotNil(tenK)
        XCTAssertNotNil(half)
        if let tenK {
            XCTAssertEqual(tenK.seconds, 1500 * pow(2, 1.06), accuracy: 0.001)
            XCTAssertEqual(tenK.sourceMeters, 5000)
        }
        if let half {
            XCTAssertEqual(half.sourceMeters, 10000)
        }
        XCTAssertEqual(result.last?.targetMeters, 21097.5)
    }

    func test_does_not_extrapolate_more_than_four_times_distance() {
        let records = [SessionRecords.StandardTime(distanceMeters: 3000, seconds: 900, isInterpolated: false)]
        let result = RacePrediction.estimate(from: records)
        XCTAssertTrue(result.allSatisfy { $0.targetMeters / $0.sourceMeters <= 4 })
        XCTAssertFalse(result.contains { $0.targetMeters == 42195 })
    }

    func test_ignores_invalid_and_short_records() {
        let records = [
            SessionRecords.StandardTime(distanceMeters: 1000, seconds: 240, isInterpolated: false),
            SessionRecords.StandardTime(distanceMeters: 5000, seconds: .nan, isInterpolated: false)
        ]
        XCTAssertTrue(RacePrediction.estimate(from: records).isEmpty)
    }

    func test_actual_target_record_is_not_overridden_by_a_slower_projection() {
        let records = [
            SessionRecords.StandardTime(distanceMeters: 10000, seconds: 3000, isInterpolated: false),
            SessionRecords.StandardTime(distanceMeters: 21097.5, seconds: 5940, isInterpolated: false)
        ]
        let estimates = RacePrediction.estimate(from: records)
        XCTAssertFalse(estimates.contains { $0.targetMeters == 21097.5 })
    }
}
