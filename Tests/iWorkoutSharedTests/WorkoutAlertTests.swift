import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct WorkoutAlertTests {
    @Test func kilometersAreTimedAndSignaledOnce() {
        var tracker = WorkoutAlertTracker()
        #expect(tracker.update(meters: 990, seconds: 297, zone: nil).isEmpty)
        // Rien ne bouge pendant deux secondes, puis un paquet de 20 m.
        #expect(tracker.update(meters: 990, seconds: 299, zone: nil).isEmpty)
        guard case .kilometer(1, let first)? = tracker.update(meters: 1010, seconds: 303, zone: nil).first else { Issue.record("premier kilomètre"); return }
        #expect(abs(first - 300) < 0.01)
        #expect(tracker.update(meters: 1015, seconds: 305, zone: nil).isEmpty)
        guard case .kilometer(2, let second)? = tracker.update(meters: 2000, seconds: 620, zone: nil).first else { Issue.record("deuxième kilomètre"); return }
        #expect(abs(second - 320) < 0.01)
    }

    @Test func aGapGivesOneAlert() {
        var tracker = WorkoutAlertTracker()
        #expect(tracker.update(meters: 3000, seconds: 900, zone: nil) == [.kilometer(3, seconds: 300)])
    }

    @Test func zoneMustLast() {
        var tracker = WorkoutAlertTracker()
        #expect(tracker.update(meters: 0, seconds: 1, zone: 2).isEmpty)
        #expect(tracker.update(meters: 0, seconds: 5, zone: 3).isEmpty)
        #expect(tracker.update(meters: 0, seconds: 9, zone: 2).isEmpty)
        #expect(tracker.update(meters: 0, seconds: 20, zone: 3).isEmpty)
        #expect(tracker.update(meters: 0, seconds: 30, zone: 3) == [.zone(3)])
        #expect(tracker.update(meters: 0, seconds: 31, zone: nil).isEmpty)
        #expect(tracker.update(meters: 0, seconds: 50, zone: 3).isEmpty)
    }

    @Test func choicesAreKept() {
        let name = "alerts-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(SessionAlert.kilometer.isOn(defaults) && !SessionAlert.zone.isOn(defaults))
        defaults.set(false, forKey: SessionAlert.kilometer.key)
        #expect(!SessionAlert.kilometer.isOn(defaults))
    }
}
