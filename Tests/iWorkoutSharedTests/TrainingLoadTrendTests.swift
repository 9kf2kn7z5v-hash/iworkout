import XCTest
@testable import iWorkoutShared

final class TrainingLoadTrendTests: XCTestCase {
    func test_empty_history_yields_zero_ema_for_every_day() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let trend = TrainingLoadTrend.compute(sessions: [], settings: AppSettings(), endingAt: end)
        XCTAssertEqual(trend.points.count, 42)
        XCTAssertEqual(trend.completeDays, 42)
        XCTAssertTrue(trend.points.allSatisfy { $0.acute == 0 && $0.chronic == 0 })
    }

    func test_session_without_valid_heart_rate_marks_day_incomplete() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let start = end.addingTimeInterval(-3600)
        var session = RunningSession(id: UUID(), startDate: start, endDate: end, sourceDevice: "watch")
        session.activeDuration = 1800
        session.distanceMeters = 5000
        let trend = TrainingLoadTrend.compute(sessions: [session], settings: AppSettings(), endingAt: end)
        XCTAssertEqual(trend.points.count, 42)
        XCTAssertEqual(trend.completeDays, 41)
        XCTAssertEqual(trend.points.last?.acute, 0)
    }

    func test_invalid_day_count_is_clamped_to_one() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let trend = TrainingLoadTrend.compute(sessions: [], settings: AppSettings(), endingAt: end, days: 0)
        XCTAssertEqual(trend.points.count, 1)
    }
}
