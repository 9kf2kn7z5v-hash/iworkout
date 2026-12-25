import Foundation
import Testing
@testable import iWorkoutShared

struct SystemVersionsTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func knownVersionIsNeverReplaced() {
        var versions = SystemVersions(watch: "26.1")
        versions.complete(with: SystemVersions(watch: "27.3", phone: "26.2"), sessionStart: start, now: start)
        versions.complete(with: SystemVersions(watch: "28.0", phone: "28.0"), sessionStart: start, now: start)
        #expect(versions.watch == "26.1")
        #expect(versions.phone == "26.2")
        #expect(versions.isSettled)
    }

    @Test func recentOrEmptyAnswerStaysOpen() {
        let later = start + SystemVersions.settlingDelay + 1
        var versions = SystemVersions()
        versions.complete(with: SystemVersions(), sessionStart: start, now: later)
        #expect(!versions.isSettled)
        versions.complete(with: SystemVersions(watch: "26.1"), sessionStart: start, now: start)
        #expect(!versions.isSettled)
        versions.complete(with: SystemVersions(), sessionStart: start, now: later)
        #expect(versions.isSettled && versions.phone == nil)
    }

    @Test func versionText() {
        #expect(SystemVersions.text(.init(majorVersion: 26, minorVersion: 6, patchVersion: 1)) == "26.6.1")
        #expect(SystemVersions.text(.init(majorVersion: 27, minorVersion: 0, patchVersion: 0)) == "27.0")
        #expect(SystemVersions.text(.init(majorVersion: 0, minorVersion: 0, patchVersion: 0)) == nil)
    }
}
