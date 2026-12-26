import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Sauvegarde et export des données")
struct PersonalDataTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ path: String, in root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func exclude(_ path: String, in root: URL) throws {
        var url = root.appendingPathComponent(path), values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func excluded(_ path: String, in root: URL) throws -> Bool {
        try URL(fileURLWithPath: root.appendingPathComponent(path).path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    // Sur Mac, Time Machine répond avec retard : retirer la marque d’un dossier échoue au hasard. iOS est constant.
    #if os(iOS)
    @Test("Les fichiers déjà exclus reviennent dans la sauvegarde, sans toucher aux données recalculables")
    func includesFormerFiles() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let personal = ["SessionJournal-v1.plist", "SessionEditions/A.edition", "iWorkout/Courses"]
        try write("journal", "SessionJournal-v1.plist", in: root)
        try write("contenu", "SessionEditions/A.edition/content.plist", in: root)
        try write("parcours", "iWorkout/Courses/B.course", in: root)
        try write("calcul", "iWorkout/session-digests.plist", in: root)
        for path in personal + ["iWorkout/session-digests.plist"] {
            try exclude(path, in: root)
            #expect(try excluded(path, in: root))
        }
        #expect(DeviceBackup.include(in: root) == 3)
        for path in personal { #expect(try !excluded(path, in: root)) }
        #expect(try excluded("iWorkout/session-digests.plist", in: root))
        #expect(try String(contentsOf: root.appendingPathComponent("SessionJournal-v1.plist"), encoding: .utf8) == "journal")
        #expect(DeviceBackup.include(in: root) == 0)
    }
    #endif

    @Test("Un journal enregistré n’est plus exclu de la sauvegarde")
    func journalStaysIncluded() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionJournalStore(directory: root)
        try await store.update { $0.distanceGoals["week"] = 20_000 }
        #expect(try !excluded("SessionJournal-v1.plist", in: root))
    }

    #if os(macOS)
    @Test("L’archive contient les données et les réglages, sans jeton, cache ni écriture en cours")
    func archive() throws {
        let root = try folder(), output = try folder(), opened = try folder()
        defer { for url in [root, output, opened] { try? FileManager.default.removeItem(at: url) } }
        let kept = ["SessionJournal-v1.plist", "SessionEditions/A.edition/content.plist", "SessionPhotos/B/photo.jpg",
                    "iWorkout/Courses/C.course", "iWorkout/sessions/D.json", "futur-stockage.json"]
        let left = ["iWorkout/session-digests.plist", "iWorkout/outbox/envoi.json", "iWorkout/sessions/.in-progress.json",
                    "SessionEditions/E.partial/content.plist"]
        for path in kept + left { try write(path, path, in: root) }

        let zip = try DataExport.archive(root: root, preferences: ["homeLayout": "x", "strava-upload-1": "2", "AppleLanguages": ["fr"]], in: output)
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path) == [zip.lastPathComponent])

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, opened.path]
        try unzip.run()
        unzip.waitUntilExit()
        #expect(unzip.terminationStatus == 0)
        let content = opened.appendingPathComponent(zip.deletingPathExtension().lastPathComponent)
        for path in kept {
            #expect(try String(contentsOf: content.appendingPathComponent("Donnees/" + path), encoding: .utf8) == path)
        }
        for path in left { #expect(!FileManager.default.fileExists(atPath: content.appendingPathComponent("Donnees/" + path).path)) }
        let settings = try PropertyListSerialization.propertyList(from: Data(contentsOf: content.appendingPathComponent("Reglages.plist")), format: nil) as? [String: Any]
        #expect(settings.map { Array($0.keys) } == ["homeLayout"])
        #expect(FileManager.default.fileExists(atPath: content.appendingPathComponent("LISEZ-MOI.txt").path))

        // Un second export remplace le premier.
        _ = try DataExport.archive(root: root, in: output)
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).count == 1)
    }

    @Test("Un fichier illisible arrête l’export au lieu de manquer en silence")
    func unreadable() throws {
        let root = try folder(), output = try folder()
        let locked = root.appendingPathComponent("SessionJournal-v1.plist")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)
            for url in [root, output] { try? FileManager.default.removeItem(at: url) }
        }
        try write("journal", "SessionJournal-v1.plist", in: root)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        #expect(throws: (any Error).self) { try DataExport.archive(root: root, in: output) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty)
    }
    #endif
}
