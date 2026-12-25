import Darwin
import Foundation
import Testing
@testable import iWorkoutShared

/// Un historique de 3 900 activités ne doit pas user le disque : iOS signale une app au-delà de 1 Go par jour.
@Suite("Écritures sur le disque", .serialized)
struct DiskWriteTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ecritures-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Les tracés d'un long historique sont lus une fois, puis plus rien n'est écrit")
    func shapes() async throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("route-shapes.plist")
        var written = [0, 0], reads = [0, 0]
        for launch in 0..<2 {
            let store = RouteShapeStore(directory: directory)
            var previous = try? FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int
            for index in 0..<3_900 {
                if await store.shape(id: "\(index)") == nil {
                    reads[launch] += 1
                    await store.set(Self.shape(index), id: "\(index)")
                }
                let now = try? FileManager.default.attributesOfItem(atPath: file.path)
                if let inode = now?[.systemFileNumber] as? Int, inode != previous { written[launch] += now?[.size] as? Int ?? 0; previous = inode }
            }
            await store.flush()
            let now = try? FileManager.default.attributesOfItem(atPath: file.path)
            if let inode = now?[.systemFileNumber] as? Int, inode != previous { written[launch] += now?[.size] as? Int ?? 0 }
        }
        print("MESURE tracés : 1re ouverture \(written[0] / 1_000) Ko, \(reads[0]) lectures ; 2e ouverture \(written[1] / 1_000) Ko, \(reads[1]) lectures")
        #expect(reads == [3_900, 0])
        #expect(written[1] == 0)
        #expect(written[0] < 10_000_000)
    }

    @Test("Empreintes : chaque séance s'écrit une fois, et le journal relu redonne tout")
    func digests() async throws {
        let directory = try folder(), url = directory.appendingPathComponent("digests.plist"), journal = url.appendingPathExtension("journal")
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = DemoTrainingHistory.sessions().prefix(60).map { SessionDigest.make($0, weather: []) }.compactMap { $0 }
        try #require(source.count >= 40)
        let store = DigestStore(url: url)
        for (index, digest) in source.enumerated() {
            await store.set(digest, stamp: "s", provisional: false)
            if index % 10 == 9 { await store.flush() }
        }
        await store.fail(UUID(), stamp: "s")
        await store.flush()
        #expect(!FileManager.default.fileExists(atPath: url.path), "rien n'est réuni tant que le journal est petit")
        #expect(await DigestStore(url: url).entries().mapValues(\.digest) == Dictionary(uniqueKeysWithValues: source.map { ($0.id, $0) }))

        // Retrait, puis arrêt brutal au milieu d'une ligne.
        let kept = Set(source.dropFirst(5).map(\.id))
        await store.keep(kept)
        await store.flush()
        let handle = try FileHandle(forWritingTo: journal)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\n{\"id\":\"coupé".utf8))
        try handle.close()
        let reopened = DigestStore(url: url)
        #expect(Set(await reopened.entries().keys) == kept)
        await reopened.set(source[0], stamp: "s", provisional: false)
        await reopened.flush()
        #expect(Set(await DigestStore(url: url).entries().keys) == kept.union([source[0].id]))

        // Sans changement, aucune écriture.
        let before = try Data(contentsOf: journal)
        await reopened.keep(kept.union([source[0].id]))
        await reopened.flush()
        #expect(try Data(contentsOf: journal) == before)
    }

    @Test("Un gros journal est réuni dans le fichier principal, sans rien perdre")
    func compaction() async throws {
        let directory = try folder(), url = directory.appendingPathComponent("digests.plist")
        defer { try? FileManager.default.removeItem(at: directory) }
        let digest = try #require(DemoTrainingHistory.sessions().first.flatMap { SessionDigest.make($0, weather: []) })
        let store = DigestStore(url: url)
        var rounds = 0
        while !FileManager.default.fileExists(atPath: url.path), rounds < 5_000 {
            for _ in 0..<50 { await store.set(digest, stamp: "\(rounds)", provisional: false); rounds += 1 }
            await store.flush()
        }
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(!FileManager.default.fileExists(atPath: url.appendingPathExtension("journal").path))
        #expect(await DigestStore(url: url).entries()[digest.id]?.digest == digest)
    }

    private static func shape(_ index: Int) -> RouteShape {
        // Une activité sur deux n'a pas de parcours, comme dans un vrai historique.
        guard index.isMultiple(of: 2) else { return RouteShape(points: [], activityTypeName: "Course") }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return RouteShape(points: (0..<60).map {
            GPSSample(timestamp: start.addingTimeInterval(Double($0) * 5), latitude: 48.8 + Double(index) * 0.0001 + sin(Double($0) / 9) * 0.01,
                      longitude: 2.3 + cos(Double($0) / 9) * 0.01, altitude: 30, horizontalAccuracy: 5, speedMs: 3)
        }, activityTypeName: "Course")
    }
}
