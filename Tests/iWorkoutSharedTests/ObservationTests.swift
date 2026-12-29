import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Observations et disponibilité")
struct ObservationTests {
    static let now = DigestFixture.now
    static let snapshot = AthleteSnapshot(DigestFixture.digests, settings: DigestFixture.settings, wellness: DemoWellness.days(now: DigestFixture.now), now: DigestFixture.now)

    @Test func observations_are_grounded() {
        for item in Self.snapshot.observations {
            print("IW_OBS [\(item.topic)] \(item.title) — \(item.detail) | \(item.evidence.map { "\($0.label): \($0.value)" }.joined(separator: " ; "))\(item.caveat.map { " (\($0))" } ?? "")")
            #expect(!item.evidence.isEmpty, "\(item.title)")
            #expect(!item.title.contains("nan") && !item.detail.contains("nan"))
        }
        for text in Self.snapshot.pending { print("IW_PENDING \(text)") }
        #expect(Self.snapshot.observations.map(\.id).count == Set(Self.snapshot.observations.map(\.id)).count)
        #expect(Self.snapshot.observations.map(\.priority) == Self.snapshot.observations.map(\.priority).sorted(by: >))
    }

    /// La forme simulée remonte de 3,32 m/s il y a 28 semaines à 3,60 aujourd'hui.
    @Test func fitness_gain_is_found() throws {
        let truth = DemoTrainingHistory.thresholdSpeed(weeksAgo: 2.5) / DemoTrainingHistory.thresholdSpeed(weeksAgo: 14)
        let item = try #require(Self.snapshot.observations.first { $0.topic == .efficiency && $0.title.contains("bpm") })
        #expect(truth > 1.01 ? item.tone == .progress : item.tone != .caution, "gain simulé \(truth) : \(item.title)")
    }

    @Test func half_record_is_explained_not_capped() throws {
        let half = try #require(Self.snapshot.projections.first { $0.target == 21_097.5 })
        #expect((half.gap ?? 0) > 0)
        #expect(Self.snapshot.observations.contains { $0.topic == .projection && $0.title.contains("semi-marathon") && $0.title.contains("prudente") })
    }

    @Test func nothing_is_said_without_history() {
        let empty = AthleteSnapshot([], settings: DigestFixture.settings, now: Self.now)
        #expect(empty.observations.isEmpty)
        #expect(empty.pending.count >= 5)
        #expect(empty.projections.isEmpty)
        #expect(empty.readiness == nil)
        let few = AthleteSnapshot(Array(DigestFixture.digests.sorted { $0.start > $1.start }.prefix(3)), settings: DigestFixture.settings, now: Self.now)
        #expect(!few.observations.contains { $0.topic == .efficiency || $0.topic == .drift || $0.topic == .stagnation })
    }

    @Test func identical_periods_are_called_stable() {
        // Même sortie répétée depuis cinq mois : aucune progression ne doit être annoncée.
        let source = DigestFixture.digests.first { $0.isRun && $0.pulseBands.count >= 3 && $0.activeSeconds > 2_400 && $0.repetitions.isEmpty }!
        let copies = stride(from: 1, to: 150, by: 3).map { ago -> SessionDigest in
            let start = Self.now.addingTimeInterval(-Double(ago) * 86_400)
            var copy = SessionDigest(id: UUID(), start: start, end: start.addingTimeInterval(source.activeSeconds), activeSeconds: source.activeSeconds,
                                     meters: source.meters, activity: source.activity, setting: source.setting, intent: nil)
            copy.pulseBands = source.pulseBands
            copy.heartSeconds = source.heartSeconds
            copy.meanHeart = source.meanHeart
            return copy
        }
        let result = AthleteSnapshot(copies, settings: DigestFixture.settings, now: Self.now)
        #expect(result.observations.contains { $0.title.contains("stable depuis trois mois") })
        #expect(!result.observations.contains { $0.tone == .progress && $0.topic == .efficiency })
    }

    /// Reprise après une coupure : la semaine habituelle est presque vide, un pourcentage serait absurde.
    @Test(arguments: [(Array(1...6) + [48, 90], "Tu reprends après une période calme"),
                      (Array(1...6) + Array(stride(from: 8, to: 90, by: 3)), "Ta charge augmente plus rapidement que d’habitude")])
    func load_after_a_break(_ days: [Int], _ title: String) throws {
        let source = try #require(DigestFixture.digests.first { $0.isRun && $0.pulseBands.count >= 3 && $0.activeSeconds > 2_400 && $0.repetitions.isEmpty })
        let copies = days.map { ago -> SessionDigest in
            let start = Self.now.addingTimeInterval(-Double(ago) * 86_400)
            var copy = SessionDigest(id: UUID(), start: start, end: start.addingTimeInterval(source.activeSeconds), activeSeconds: source.activeSeconds,
                                     meters: source.meters, activity: source.activity, setting: source.setting, intent: nil)
            copy.pulseBands = source.pulseBands
            copy.heartSeconds = source.heartSeconds
            copy.meanHeart = source.meanHeart
            return copy
        }
        let result = AthleteSnapshot(copies, settings: DigestFixture.settings, now: Self.now)
        let item = try #require(result.observations.first { $0.topic == .load && $0.tone == .caution })
        #expect(item.title == title)
        #expect(item.detail.firstMatch(of: /\d{3,} %/) == nil, "\(item.detail)")
    }

    @Test func drift_onset() {
        func minutes(_ count: Int, _ efficiency: (Int) -> Double) -> [SessionDigest.PulseMinute] {
            (8..<count).map { .init(active: Double($0) * 60, bpm: 150, meters: 180 * efficiency($0)) }
        }
        #expect(SessionDigest.drift(minutes(100) { _ in 1 }).onset == nil)
        #expect(SessionDigest.drift(minutes(100) { _ in 1 }).covered == 6_000)
        let late = SessionDigest.drift(minutes(110) { $0 < 70 ? 1 : 0.9 }).onset ?? 0
        #expect(abs(late - 4_000) < 400, "\(late)")
        // Un passage lent suivi d'un retour à la normale n'est pas une dérive.
        #expect(SessionDigest.drift(minutes(110) { (60..<75).contains($0) ? 0.85 : 1 }).onset == nil)
        #expect(SessionDigest.drift(minutes(40) { _ in 1 }).covered == nil)
    }

    @Test func readiness_components() throws {
        let days = DemoWellness.days(now: Self.now)
        let state = Readiness(days, load: Self.snapshot.load, now: Self.now)
        let score = try #require(state.score)
        #expect((0...100).contains(score))
        #expect(state.components.count == 4)
        #expect(state.unusual.isEmpty)
        // Une semaine anormale doit se voir dans chaque composante concernée et dans la valeur.
        let worse = days.map { day -> WellnessDay in
            guard Self.now.timeIntervalSince(day.day) < 7 * 86_400 else { return day }
            var copy = day
            copy.hrv = day.hrv.map { $0 * 0.6 }
            copy.restingHeart = day.restingHeart.map { $0 + 9 }
            copy.sleepSeconds = day.sleepSeconds.map { $0 - 7_200 }
            return copy
        }
        let low = Readiness(worse, load: Self.snapshot.load, now: Self.now)
        #expect((low.score ?? 100) < score - 25)
        #expect(low.unusual.count >= 2)
        // Sans donnée nocturne : pas de valeur inventée à partir de la seule charge.
        #expect(Readiness([], load: Self.snapshot.load, now: Self.now).score == nil)
        #expect(Readiness(days.filter { Self.now.timeIntervalSince($0.day) < 9 * 86_400 }, load: nil, now: Self.now).score == nil)
    }

    @Test func usual_routes() throws {
        func track(_ latitude: Double, _ offset: Double, reversed: Bool = false) -> RouteShape {
            let points = (0...60).map { step -> TrackCoordinate in
                let angle = Double(step) / 60 * 2 * .pi
                return TrackCoordinate(latitude: latitude + 0.008 * sin(angle) + offset, longitude: 2.35 + 0.012 * (1 - cos(angle)))
            }
            return RouteShape(lines: [reversed ? points.reversed() : points])
        }
        func run(_ ago: Double, _ shape: RouteShape, seconds: Double, meters: Double = 5_600) -> SessionDigest {
            let start = Self.now.addingTimeInterval(-ago * 86_400)
            var item = SessionDigest(id: UUID(), start: start, end: start.addingTimeInterval(seconds), activeSeconds: seconds, meters: meters,
                                     activity: "Course à pied", setting: .outdoor, intent: nil)
            item.track = shape
            return item
        }
        let digests = [run(1, track(48.85, 0.0001), seconds: 1_600), run(8, track(48.85, -0.0001), seconds: 1_650), run(15, track(48.85, 0), seconds: 1_700),
                       run(3, track(48.90, 0), seconds: 1_500), run(5, track(48.85, 0), seconds: 1_500, meters: 11_000)]
        let routes = RouteMatcher.routes(digests)
        let route = try #require(routes.first)
        #expect(routes.count == 1)
        #expect(route.passages.count == 3)
        #expect(route.best?.seconds == 1_600)
        #expect(route.rank(digests[2].id) == 3)
        #expect(route.id == digests[2].id)
    }
}
