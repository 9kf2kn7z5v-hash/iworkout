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

    @Test("Le modèle de la montre donne son nom, sans rien deviner")
    func watchNames() {
        #expect(SystemVersions.watchName("Watch6,9") == "Apple Watch Series 7 cellulaire")
        #expect(SystemVersions.watchName("Watch6,7") == "Apple Watch Series 7")
        #expect(SystemVersions.watchName("Watch6,18") == "Apple Watch Ultra")
        #expect(SystemVersions.watchName("Watch99,1") == "Apple Watch")
        #expect(SystemVersions.watchName("iPhone17,1") == "Apple Watch")
        // Une séance déjà réglée reçoit son modèle sans perdre ses versions.
        var versions = SystemVersions(watch: "26.6.1", phone: "27.4")
        versions.complete(with: SystemVersions(watch: "27.0", watchModel: "Watch6,9"), sessionStart: Date())
        #expect(versions.watch == "26.6.1" && versions.watchModel == "Watch6,9")
    }
}
