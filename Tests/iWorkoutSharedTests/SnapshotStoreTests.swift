import Foundation
import Testing
@testable import iWorkoutShared

@Suite(.serialized) struct SnapshotStoreTests {
    /// Une écriture lancée avant la fin de séance ne la fait pas réapparaître ensuite.
    @Test func removalWinsOverEarlierWrites() throws {
        let previous = SessionSnapshotStore.load()
        defer { if let previous { try? SessionSnapshotStore.save(previous) } }
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(3_600), sourceDevice: "watch")
        session.heartRateSamples = (0..<3_600).map { MetricSample(timestamp: start.addingTimeInterval(Double($0)), value: 140) }
        for _ in 0..<5 { SessionSnapshotStore.save(session) { _ in } }
        #expect(SessionSnapshotStore.load()?.id == session.id)
        SessionSnapshotStore.save(session) { _ in }
        SessionSnapshotStore.remove()
        #expect(SessionSnapshotStore.load() == nil)
    }
}
