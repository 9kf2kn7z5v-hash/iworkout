import Foundation
import Testing
import iWorkoutShared

@Suite("Versions locales et montage d’activités")
struct ActivityEditorTests {
    private let t0 = Date(timeIntervalSince1970: 1_731_000_000)

    private func activity(offset: Double = 0) -> RunningSession {
        let start = t0.addingTimeInterval(offset)
        var s = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(100), sourceDevice: "test")
        s.distanceMeters = 200
        s.activeDuration = 100
        s.healthKitUUID = UUID().uuidString
        s.stepCountSource = .healthKit
        s.activeEnergyKcal = 10
        s.totalEnergyKcal = 12
        s.activeEnergyIntervals = [.init(start: start, end: s.endDate, kilocalories: 10)]
        for i in 0...100 {
            let time = start.addingTimeInterval(Double(i))
            s.distanceSamples.append(.init(timestamp: time, value: Double(i) * 2))
            s.stepCountSamples.append(.init(timestamp: time, value: Double(i) * 3))
            s.heartRateSamples.append(.init(timestamp: time, value: Double(100 + i)))
            s.gpsPoints.append(.init(timestamp: time, latitude: 46 + Double(i) / 55_000, longitude: 1, altitude: 100,
                                     horizontalAccuracy: 5, speedMs: 2))
        }
        return s
    }

    @Test("Copie sans double compte et sans perte d’agrégat")
    func copy() throws {
        var s = activity()
        s.avgHeartRate = 151
        s.heartRateSamples = []
        let copy = try #require(ActivityEditor.apply(.copy, to: s).first?.session)
        #expect(copy.id != s.id)
        #expect(copy.healthKitUUID == nil)
        #expect(copy.avgHeartRate == 151)
        #expect(copy.heartRateSamples.isEmpty)
        #expect(copy.distanceSamples == s.distanceSamples)
        #expect(s.healthKitUUID != nil)
    }

    @Test("Découpage au milieu de deux points et décompte des pauses")
    func trim() throws {
        var s = activity()
        s.pauses = [.init(start: t0 + 29, end: t0 + 36)]
        s.activeDuration = 93
        let axis = EditDistanceAxis(session: s)
        #expect(axis.date(at: 61) == t0 + 30.5)
        #expect(axis.meters(at: t0 + 30.5) == 61)
        let cut = PauseInterval(start: t0 + 30.5, end: t0 + 70.5)
        let edit = try #require(ActivityEditor.apply(.keep(cut), to: s).first?.session)
        #expect(edit.distanceMeters == 80)
        #expect(edit.activeDuration == 34.5)
        #expect(edit.pausedDuration == 5.5)
        #expect(edit.totalDuration == 40)
        #expect(edit.totalSteps == 120)
        #expect(edit.maxHeartRate == 170)
        #expect(edit.activeEnergyKcal == 4)
        #expect(edit.totalEnergyKcal == nil)
        #expect(edit.distanceSamples.first?.value == 0)
        #expect(edit.distanceSamples.last?.value == 80)
        #expect(edit.gpsPoints.count == 40)
    }

    @Test("Coupes superposées, chronologie et segments GPX distincts")
    func remove() throws {
        let s = activity()
        let cuts = [PauseInterval(start: t0 + 20, end: t0 + 40), PauseInterval(start: t0 + 30, end: t0 + 60)]
        let edit = try #require(ActivityEditor.apply(.remove(cuts), to: s).first)
        #expect(edit.session.activeDuration == 60)
        #expect(edit.session.distanceMeters == 120)
        #expect(edit.session.heartRateSamples[20].timestamp == t0 + 20)
        #expect(edit.session.heartRateSamples[20].value == 160)
        #expect(edit.spans.count == 2)
        #expect(edit.tracks.count == 2)
        #expect(edit.gpx().components(separatedBy: "<trkseg>").count == 3)
        #expect(edit.session.zoneSeconds.values.reduce(0, +) == 60)
        #expect(edit.session.distanceSamples.count == 61)
        #expect(edit.session.totalSteps == 180)
        #expect(edit.session.activeEnergyKcal == 6)
    }

    @Test("Scission à plusieurs marqueurs sans échantillons partagés")
    func split() throws {
        let s = activity()
        let parts = try ActivityEditor.apply(.split([t0 + 80, t0 + 20, t0 + 20]), to: s)
        #expect(parts.map(\.session.distanceMeters) == [40, 120, 40])
        #expect(parts.flatMap(\.session.heartRateSamples) == s.heartRateSamples)
        #expect(parts.flatMap(\.session.gpsPoints) == s.gpsPoints)
        #expect(Set(parts.map(\.id)).count == 3)
    }

    @Test("Fusion chronologique, temps morts gardés ou supprimés")
    func merge() throws {
        let a = activity(), b = activity(offset: 150), c = activity(offset: 300)
        for compact in [true, false] {
            let match = try ActivityEditor.apply(.merge([a, b], preserveGaps: !compact), to: c)
            let edit = try #require(match.first)
            #expect(edit.spans.map(\.source) == [a.id, b.id, c.id])
            #expect(edit.session.totalDuration == (compact ? 300 : 400))
            #expect(edit.session.activeDuration == 300)
            #expect(edit.session.pausedDuration == (compact ? 0 : 100))
            #expect(edit.session.distanceMeters == 600)
            #expect(edit.session.distanceSamples.last?.value == 600)
            #expect(edit.session.totalSteps == 900)
            #expect(edit.session.activeEnergyKcal == 30)
            #expect(edit.session.totalEnergyKcal == 36)
            #expect(edit.tracks.count == 3)
        }
    }

    @Test("Chevauchement retiré, doublons et coupes invalides refusés")
    func duplicate() throws {
        let s = activity()
        let edit = try #require(ActivityEditor.apply(.merge([activity(offset: 75)], preserveGaps: false), to: s).first)
        #expect(edit.removedOverlap == 25)
        #expect(edit.session.activeDuration == 175)
        #expect(edit.session.distanceMeters == 350)
        #expect(edit.session.totalEnergyKcal == nil)
        #expect(throws: ActivityEditor.Failure.self) { try ActivityEditor.apply(.merge([s], preserveGaps: false), to: s) }
        #expect(throws: ActivityEditor.Failure.self) { try ActivityEditor.apply(.remove([.init(start: self.t0, end: self.t0 + 100)]), to: s) }
        #expect(throws: ActivityEditor.Failure.self) { try ActivityEditor.apply(.split([self.t0]), to: s) }
    }

    @Test("Détection des arrêts sans confondre trou GPS et arrêt")
    func stops() {
        var s = activity()
        s.gpsPoints = []
        s.distanceSamples = (0...100).compactMap { i in
            if (41..<70).contains(i) { return nil }
            let d = min(10, i) + max(0, min(i, 40) - 30) + max(0, i - 70)
            return MetricSample(timestamp: t0 + Double(i), value: Double(d) * 2)
        }
        let pauses = ActivityEditor.stops(s, thresholdMs: 0.5, minimum: 10)
        #expect(pauses == [.init(start: t0 + 10, end: t0 + 30)])
    }

    @Test("Correction de distance, altitude, confidentialité et conservation de l’original")
    func corrections() throws {
        let s = activity()
        var corrections = ActivityEditor.Adjustments()
        corrections.privacyRadius = 15
        corrections.privacyCenter = s.gpsPoints[50]
        corrections.distance = 201
        corrections.altitudeOffset = -5
        let edit = try #require(ActivityEditor.apply(.copy, to: s, adjustments: corrections).first?.session)
        #expect(edit.distanceSamples.last?.value == 201)
        #expect(edit.gpsPoints.first?.altitude == 95)
        #expect(edit.gpsPoints.count < 90)
        #expect(!edit.gpsPoints.contains { $0.timestamp == self.t0 + 50 })
        #expect(s.gpsPoints.count == 101)
        #expect(s.gpsPoints.first?.altitude == 100)
        corrections.hideAllLocations = true
        let hidden = try #require(ActivityEditor.apply(.copy, to: s, adjustments: corrections).first?.session)
        #expect(hidden.gpsPoints.isEmpty)
        #expect(hidden.weather.isEmpty)
    }

    @Test("Sauvegarde atomique, annulation et restauration d’une édition")
    func persistence() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = EditedSessionsStore(directory: folder)
        let s = activity()
        let edition = SessionEdition(operation: "Scinder", edits: try ActivityEditor.apply(.split([t0 + 50]), to: s))
        try await store.save(edition)
        let list = try await store.list()
        #expect(list.first?.sources == [s.id])
        #expect(list.first?.count == 2)
        let reloaded = try await store.load(edition.id)
        #expect(reloaded.edits.map(\.session) == edition.edits.map(\.session))
        try await store.setArchived(true, id: edition.id)
        #expect(try await store.list().isEmpty)
        try await store.setArchived(false, id: edition.id)
        #expect(try await store.list().count == 1)
        try await store.setArchived(true, id: edition.id)
        try await store.deleteArchived(edition.id)
        #expect(try await store.list(archived: true).isEmpty)
    }

    @Test("Une zone privée ne doit pas être traversée par un raccord GPX, même après réédition")
    func privacyGaps() throws {
        let source = activity()
        var corrections = ActivityEditor.Adjustments()
        corrections.privacyRadius = 4
        corrections.privacyCenter = source.gpsPoints[50]
        let first = try #require(ActivityEditor.apply(.copy, to: source, adjustments: corrections).first)
        #expect(first.tracks.count == 2)
        let second = try #require(ActivityEditor.apply(.keep(.init(start: t0 + 10, end: t0 + 85)),
                                                     to: first.session, parent: first).first)
        #expect(second.tracks.count == 2)
        #expect(second.spans.first?.source == source.id)
        #expect(second.spans.first?.originalStart == t0 + 10)
        #expect(second.parentID == first.id)
        #expect(second.gpx().components(separatedBy: "<trkseg>").count == 3)
    }

    @Test("Fusion de résumés sans créer artificiellement une série")
    func aggregates() throws {
        var a = activity(), b = activity(offset: 150)
        a.heartRateSamples = []
        b.heartRateSamples = []
        a.avgHeartRate = 120
        b.avgHeartRate = 170
        a.hkElevationAscendedMeters = 35
        b.hkElevationAscendedMeters = 15
        a.distanceMeters = 199
        let result = try #require(ActivityEditor.apply(.merge([a], preserveGaps: true), to: b).first?.session)
        #expect(result.avgHeartRate == 145)
        #expect(result.heartRateSamples.isEmpty)
        #expect(result.hkElevationAscendedMeters == 50)
        #expect(result.distanceSamples.last?.value == 399)
        #expect(result.distanceMeters == 399)
        #expect(zip(result.distanceSamples, result.distanceSamples.dropFirst()).allSatisfy { $0.value <= $1.value })
    }
}
