import Foundation
import Testing
@testable import iWorkoutShared

/// Historique simulé et empreintes, calculés une seule fois pour toutes les vérifications.
enum DigestFixture {
    static let now = Date()
    static let plans = DemoTrainingHistory.plans()
    static let sessions = DemoTrainingHistory.sessions(now: now, step: 5)
    static let digests: [SessionDigest] = {
        let source = sessions
        let box = ResultBox(count: source.count)
        DispatchQueue.concurrentPerform(iterations: source.count) { box.set($0, SessionDigest.make(source[$0])) }
        return box.values.compactMap { $0 }
    }()
    static let settings: AppSettings = {
        var value = AppSettings()
        value.maxHeartRateBpm = Int(DemoTrainingHistory.maxHeartRate)
        value.restingHeartRateBpm = Int(DemoTrainingHistory.restingHeartRate)
        value.heartRateZones = HeartRateZones(zones: DemoTrainingHistory.zones)
        return value
    }()

    final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var values: [SessionDigest?]
        init(count: Int) { values = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ value: SessionDigest) { lock.lock(); values[index] = value; lock.unlock() }
    }
}

@Suite("Empreintes de séances")
struct SessionDigestTests {
    @Test func half_marathon_truth() throws {
        let half = try #require(DigestFixture.digests.first { $0.meters > 21_000 && $0.intent == .race })
        let effort = try #require(half.efforts.first { $0.target == .meters(21_097.5) })
        #expect(abs(effort.seconds - DemoTrainingHistory.halfMarathonSeconds) < 1)
        #expect(half.kind(DigestFixture.settings) == .race)
        #expect(effort.context?.meanHeart != nil)
        #expect((effort.context?.maxHeart ?? 0) >= (effort.context?.meanHeart ?? 0))
    }

    @Test func trimp_matches_reference_calculator() throws {
        let settings = DigestFixture.settings
        for index in stride(from: 0, to: DigestFixture.sessions.count, by: 17) {
            let session = DigestFixture.sessions[index]
            let expected = TrimpCalculator.compute(.init(heartRateSamples: session.heartRateSamples, zones: settings.heartRateZones,
                                                         restingHeartRateBpm: Double(settings.restingHeartRateBpm),
                                                         maxHeartRateBpm: Double(settings.maxHeartRateBpm), gender: settings.trimpGender,
                                                         activeDuration: session.activeDuration, distanceMeters: session.distanceMeters,
                                                         pauses: session.pauses, startDate: session.startDate, endDate: session.endDate))
            let value = try #require(DigestFixture.digests[index].trimp(settings))
            let reference = try #require(expected?.totalTrimp)
            #expect(abs(value - reference) <= 0.01 * reference, "séance \(index) : \(value) au lieu de \(reference)")
        }
    }

    @Test func intervals_are_found_only_where_they_exist() {
        for (plan, digest) in zip(DigestFixture.plans, DigestFixture.digests) {
            if plan.kind == .intervals {
                // 2 km d'échauffement puis des blocs de 800 m + 200 m, tronqués par la distance prévue.
                let expected = min(6, Int((plan.meters - 1_800) / 1_000))
                #expect(digest.repetitions.count == expected, "J-\(plan.daysAgo) : \(digest.repetitions.count) répétitions")
                for item in digest.repetitions { #expect(abs(item.meters - 800) < 90, "\(item.meters) m") }
            } else {
                #expect(digest.repetitions.isEmpty, "J-\(plan.daysAgo) \(plan.kind) : \(digest.repetitions.count) répétitions")
            }
        }
    }

    @Test func kinds_are_recognized_without_declaration() {
        var errors: [String] = []
        for (plan, digest) in zip(DigestFixture.plans, DigestFixture.digests) where plan.kind != .race {
            var free = digest
            free.intent = nil
            let kind = free.kind(DigestFixture.settings)
            let accepted: Set<SessionKind> = switch plan.kind {
            case .easy: [.easy, .recovery]
            case .long: [.long, .easy]
            case .tempo: [.tempo]
            case .intervals: [.intervals]
            case .race: [.race]
            }
            if !accepted.contains(kind) { errors.append("J-\(plan.daysAgo) \(plan.kind) → \(kind)") }
        }
        #expect(errors.isEmpty, "\(errors.count) écarts : \(errors.prefix(6))")
    }

    /// À 150 bpm, l'allure plate mesurée suit l'évolution connue du seuil.
    @Test func speed_at_heart_rate_follows_fitness() {
        func mean(_ weeks: ClosedRange<Double>) -> Double? {
            let digests = zip(DigestFixture.plans, DigestFixture.digests).filter { weeks.contains(Double($0.0.daysAgo) / 7) }.map(\.1)
            return RunningMath.median(digests.compactMap { $0.speed(atHeart: 150) })
        }
        let best = mean(46...52), low = mean(26...30), now = mean(0...4)
        #expect(best != nil && low != nil && now != nil)
        if let best, let low, let now {
            #expect(low < now && now < best, "\(low) < \(now) < \(best)")
            let truth = DemoTrainingHistory.thresholdSpeed(weeksAgo: 2) / DemoTrainingHistory.thresholdSpeed(weeksAgo: 28)
            #expect(abs(now / low - truth) < 0.03, "\(now / low) au lieu de \(truth)")
        }
    }

    @Test func digest_is_compact_and_stable() throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(DigestFixture.digests)
        #expect(data.count < 3_500_000, "\(data.count) octets pour \(DigestFixture.digests.count) séances")
        #expect(try PropertyListDecoder().decode([SessionDigest].self, from: data) == DigestFixture.digests)
    }
}

@Suite("Pente, montées et silhouettes")
struct TerrainFoundationTests {
    @Test func minetti_reference_values() {
        #expect(abs(GradeAdjustment.factor(0) - 1) < 1e-9)
        #expect(abs(GradeAdjustment.cost(0.1) - 5.97) < 0.1)
        #expect(GradeAdjustment.factor(0.1) > 1.55 && GradeAdjustment.factor(0.1) < 1.75)
        #expect(GradeAdjustment.factor(-0.1) < 1 && GradeAdjustment.factor(-0.1) > 0.7)
        // Une descente très raide coûte à nouveau plus cher que le plat.
        #expect(GradeAdjustment.factor(-0.4) > GradeAdjustment.factor(-0.2))
        #expect(GradeAdjustment.factor(.nan) == 1)
    }

    private func line(grade: Double, meters: Double, noise: Double = 0, start: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> [GPSSample] {
        stride(from: 0, through: Int(meters / 3), by: 1).map { i in
            let d = Double(i) * 3
            return GPSSample(timestamp: start.addingTimeInterval(Double(i)), latitude: 48.8 + d / 111_195, longitude: 2.3,
                             altitude: 50 + d * grade + (i % 2 == 0 ? noise : -noise), horizontalAccuracy: 5, speedMs: 3)
        }
    }

    @Test func constant_grade_is_measured_despite_altitude_noise() throws {
        let factor = try #require(GradeAdjustment.mean_factor(GradeAdjustment.slices(line(grade: 0.05, meters: 2_000, noise: 0.6))))
        #expect(abs(factor - GradeAdjustment.factor(0.05)) < 0.02)
        let flat = try #require(GradeAdjustment.mean_factor(GradeAdjustment.slices(line(grade: 0, meters: 2_000, noise: 0.6))))
        #expect(abs(flat - 1) < 0.01, "plat bruité : \(flat)")
    }

    @Test func effort_distance_counts_ten_meters_per_climbed_meter() throws {
        #expect(GradeAdjustment.effort_meters(10_000, ascent: 250) == 12_500)
        #expect(GradeAdjustment.effort_meters(10_000, ascent: 0) == 10_000)
        #expect(GradeAdjustment.effort_meters(10_000, ascent: nil) == nil)
        #expect(GradeAdjustment.effort_meters(0, ascent: 20) == nil)
        var session = RunningSession(id: UUID(), startDate: Date(timeIntervalSince1970: 1_700_000_000),
                                     endDate: Date(timeIntervalSince1970: 1_700_000_700), sourceDevice: "watch")
        session.distanceMeters = 2_000
        session.gpsPoints = line(grade: 0.05, meters: 2_000)
        // Sans altimètre, le dénivelé vient du GPS : 100 m gravis sur 2 km.
        #expect(abs(try #require(GradeAdjustment.effort_meters(session)) - 3_000) < 40)
        session.hkElevationAscendedMeters = 130
        #expect(GradeAdjustment.effort_meters(session) == 3_300)
    }

    @Test func slices_follow_the_altimeter_when_it_exists() throws {
        let raw = GradeAdjustment.slices(line(grade: 0.05, meters: 2_000))
        let up = raw.reduce(0) { $0 + max(0, $1.climb) }
        let scaled = GradeAdjustment.calibrated(raw, ascent: up * 1.3, descent: 0)
        #expect(abs(scaled.reduce(0) { $0 + max(0, $1.climb) } - up * 1.3) < 0.01)
        #expect(GradeAdjustment.calibrated(raw, ascent: nil, descent: nil) == raw)
        // Deux sources contradictoires : le profil n'est pas déformé au-delà du double.
        #expect(GradeAdjustment.calibrated(raw, ascent: up * 10, descent: nil).reduce(0) { $0 + $1.climb } < up * 2.01)
    }

    @Test func pauses_and_jumps_are_not_bridged() {
        let a = line(grade: 0, meters: 600)
        let b = line(grade: 0, meters: 600, start: Date(timeIntervalSince1970: 1_700_001_000)).map {
            GPSSample(timestamp: $0.timestamp, latitude: $0.latitude + 0.1, longitude: $0.longitude, altitude: 400, horizontalAccuracy: 5, speedMs: 3)
        }
        let slices = GradeAdjustment.slices(a + b)
        #expect(slices.allSatisfy { abs($0.climb) < 1 && $0.meters < 100 })
    }

    @Test func climbs_are_located() throws {
        // 1 km plat, 1 km à 6 %, 500 m plats, 800 m de descente, 600 m à 8 %.
        var vertices: [ClimbDetector.Vertex] = [], altitude = 100.0
        for i in 0...390 {
            let meters = Double(i) * 10
            let grade = switch meters { case ..<1_000: 0.0; case ..<2_000: 0.06; case ..<2_500: 0.0; case ..<3_300: -0.05; default: 0.08 }
            vertices.append(.init(meters: meters, altitude: altitude))
            altitude += 10 * grade
        }
        let climbs = ClimbDetector.climbs(vertices)
        #expect(climbs.count == 2)
        let first = try #require(climbs.first), last = try #require(climbs.last)
        #expect(abs(first.startMeters - 1_000) < 30 && abs(first.gain - 60) < 1 && abs(first.grade - 0.06) < 0.004)
        #expect(abs(last.startMeters - 3_300) < 30 && abs(last.gain - 48) < 1.5 && abs(last.steepest - 0.08) < 0.005)
        #expect(ClimbDetector.climbs([ClimbDetector.Vertex]()).isEmpty)
    }

    @Test func track_survives_encoding() {
        let points = (0..<500).map { TrackCoordinate(latitude: 48.8 + sin(Double($0) / 40) * 0.02, longitude: 2.3 + Double($0) * 0.0001) }
        let decoded = EncodedTrack(points).coordinates
        #expect(decoded.count == points.count)
        #expect(zip(points, decoded).allSatisfy { $0.meters(to: $1) < 1.2 })
        #expect(EncodedTrack([]).coordinates.isEmpty)
        let simple = TrackSimplifier.simplify(points, limit: 80)
        #expect(simple.count <= 80 && simple.first == points.first && simple.last == points.last)
        // Aucun point d'origine n'est à plus de quelques mètres de la silhouette.
        let scale = 111_320 * cos(48.8 * .pi / 180)
        func flat(_ point: TrackCoordinate) -> (Double, Double) { ((point.longitude - 2.3) * scale, (point.latitude - 48.8) * 110_540) }
        for point in points {
            let (px, py) = flat(point)
            let nearest = zip(simple, simple.dropFirst()).map { pair -> Double in
                let (ax, ay) = flat(pair.0), (bx, by) = flat(pair.1)
                let dx = bx - ax, dy = by - ay
                let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / max(1e-9, dx * dx + dy * dy)))
                return hypot(px - ax - t * dx, py - ay - t * dy)
            }.min() ?? .infinity
            #expect(nearest < 25, "écart de \(nearest) m")
        }
    }

    /// Une sortie de quatre heures garde une silhouette continue, et une coupure de signal reste une coupure.
    @Test func long_run_silhouette_keeps_only_real_gaps() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let points = (0..<14_400).map { i -> GPSSample in
            let angle = Double(i) / 14_400 * 2 * .pi
            return GPSSample(timestamp: start.addingTimeInterval(Double(i)), latitude: 48.8 + 0.06 * sin(angle), longitude: 2.3 + 0.09 * cos(angle),
                             altitude: 50, horizontalAccuracy: 5, speedMs: 3)
        }
        let whole = RouteShape(points: points, activityTypeName: "Course à pied")
        #expect(whole.lines.count == 1 && whole.coordinates.count <= 160)
        let split = RouteShape(points: points.enumerated().filter { !(5_000..<6_000).contains($0.offset) }.map(\.element), activityTypeName: "Course à pied")
        #expect(split.lines.count == 2, "La coupure ne doit pas être reliée.")
        #expect(RouteShape(points: Array(points.prefix(1)), activityTypeName: "Course à pied").isEmpty)
    }

    @Test func closed_loop_is_not_collapsed() {
        let loop = (0...200).map { TrackCoordinate(latitude: 48.8 + 0.01 * sin(Double($0) / 200 * 2 * .pi), longitude: 2.3 + 0.01 * cos(Double($0) / 200 * 2 * .pi)) }
        #expect(TrackSimplifier.simplify(loop).count > 12)
    }
}

@Suite("Index des séances")
struct SessionIndexTests {
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("index-" + UUID().uuidString) }

    @Test func summaries_keep_totals_and_drop_series() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        let session = DigestFixture.sessions[3]
        try store.save(session)
        let summary = try #require(store.load_summaries().first)
        #expect(summary.id == session.id && summary.isSummary)
        #expect(summary.distanceMeters == session.distanceMeters && summary.activeDuration == session.activeDuration)
        #expect(summary.avgHeartRate == session.avgHeartRate && summary.zoneSeconds == session.zoneSeconds && summary.weather == session.weather)
        #expect(summary.heartRateSamples.isEmpty && summary.distanceSamples.isEmpty && summary.powerSamples.isEmpty)
        #expect(summary.gpsPoints.isEmpty, "Un résumé ne contient aucun point horodaté.")
        let shape = try #require(summary.routeShape)
        #expect(shape.coordinates.count >= 2 && shape.coordinates.count <= 170)
        // La séance complète reste intacte sur le disque.
        #expect(store.load(id: session.id) == session)
    }

    @Test func a_summary_can_never_replace_a_session() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        let session = DigestFixture.sessions[4]
        try store.save(session)
        let summary = try #require(store.load_summaries().first)
        #expect(throws: SessionStoreError.self) { try store.save(summary) }
        #expect(store.load(id: session.id)?.heartRateSamples.count == session.heartRateSamples.count)
    }

    @Test func changes_and_deletions_are_seen() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        for session in DigestFixture.sessions.prefix(5) { try store.save(session) }
        #expect(store.load_summaries().count == 5)
        var edited = DigestFixture.sessions[0]
        edited.distanceMeters = 1_234
        edited.name = "Renommée"
        try store.save(edited)
        store.delete(id: DigestFixture.sessions[1].id)
        let summaries = store.load_summaries()
        #expect(summaries.count == 4)
        #expect(summaries.first { $0.id == edited.id }?.distanceMeters == 1_234)
        #expect(summaries.first { $0.id == edited.id }?.name == "Renommée")
        #expect(summaries.map(\.startDate) == summaries.map(\.startDate).sorted(by: >))
        #expect(store.contains(id: edited.id) && !store.contains(id: UUID()))
    }

    @Test func updates_apply_to_the_full_session() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        let session = DigestFixture.sessions[2]
        try store.save(session)
        let updated = try store.update(id: session.id) { $0.comment = "Essai" }
        #expect(updated?.comment == "Essai")
        #expect(store.load(id: session.id)?.heartRateSamples == session.heartRateSamples)
        #expect(try store.update(id: session.id) { $0.comment = "Essai" } == nil, "Sans changement, rien n’est réécrit.")
        #expect(try store.update(id: UUID()) { $0.comment = "x" } == nil)
    }

    @Test func damaged_index_is_rebuilt() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        try store.save(DigestFixture.sessions[0])
        _ = store.load_summaries()
        try Data("abîmé".utf8).write(to: folder.appendingPathComponent("summary-index.plist"))
        #expect(store.load_summaries().count == 1)
    }

    /// Mesure de référence : lecture complète contre index, sur l'historique simulé.
    @Test func index_is_far_faster_than_full_decoding() throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(directory: folder)
        for session in DigestFixture.sessions.suffix(60) { try store.save(session) }
        let clock = ContinuousClock()
        let full = clock.measure { _ = store.load_all() }
        let first = clock.measure { _ = store.load_summaries() }
        let cached = clock.measure { _ = store.load_summaries() }
        print("INDEX 60 séances — complet \(full), premier index \(first), index prêt \(cached)")
        #expect(cached < full / 10)
    }
}

@Suite("Cache des empreintes")
struct DigestStoreTests {
    @Test func entries_expire_only_when_the_source_changes() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("digests-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: url) }
        let digest = DigestFixture.digests[0]
        var session = DigestFixture.sessions[0]
        let stamp = DigestStore.stamp(session)
        let store = DigestStore(url: url)
        await store.set(digest, stamp: stamp, provisional: false)
        await store.flush()
        let reopened = await DigestStore(url: url).entries()
        let entry = try #require(reopened[digest.id])
        #expect(entry.digest == digest && DigestStore.isCurrent(entry, stamp: stamp))
        session.revision += 1
        #expect(!DigestStore.isCurrent(entry, stamp: DigestStore.stamp(session)))
        let provisional = DigestStore.Entry(digest: digest, stamp: stamp, computed: Date(), provisional: true)
        #expect(DigestStore.isCurrent(provisional, stamp: stamp))
        #expect(!DigestStore.isCurrent(provisional, stamp: stamp, now: Date().addingTimeInterval(DigestStore.settlingRetry + 1)))
        await store.keep([])
        #expect(await store.entries().isEmpty)
    }
}
