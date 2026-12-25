import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Modèle aérobie")
struct AerobicModelTests {
    @Test func published_table_values() throws {
        // Tables de Daniels, arrondies : indice 50 → 5 km 19:57, 10 km 41:21, semi 1:31:35, marathon 3:10:49.
        for (meters, expected) in [(5_000.0, 1_197.0), (10_000, 2_481), (21_097.5, 5_495), (42_195, 11_449)] {
            let value = try #require(AerobicModel.seconds(meters: meters, index: 50))
            #expect(abs(value / expected - 1) <= 0.002, "\(meters) m : \(value)")
        }
    }

    @Test func index_and_time_are_inverse() throws {
        for meters in [3_000.0, 5_000, 15_000, 42_195] {
            for index in [32.0, 45, 60, 75] {
                let time = try #require(AerobicModel.seconds(meters: meters, index: index))
                #expect(abs(try #require(AerobicModel.index(meters: meters, seconds: time)) - index) < 0.01)
            }
        }
    }

    @Test func impossible_inputs_give_nothing() {
        #expect(AerobicModel.index(meters: 5_000, seconds: 0) == nil)
        #expect(AerobicModel.index(meters: 5_000, seconds: 200) == nil)
        #expect(AerobicModel.index(meters: .nan, seconds: 1_200) == nil)
        #expect(AerobicModel.seconds(meters: 5_000, index: 200) == nil)
        #expect(AerobicModel.effortLevel(meanHeart: 150, seconds: 1_200, resting: 60, maximum: 65) == nil)
    }
}

@Suite("Repères et projections")
struct RaceProjectionTests {
    static let profile = PhysiologyProfile(DigestFixture.digests, settings: DigestFixture.settings, now: DigestFixture.now)
    static let projector = RaceProjector(DigestFixture.digests, settings: DigestFixture.settings, now: DigestFixture.now)

    /// Vérité de l'historique simulé : un semi se court à 96,5 % de la vitesse au seuil du
    /// moment, 3,60 m/s aujourd'hui contre 3,76 à l'époque du record.
    @Test func half_marathon_projection_follows_current_shape() throws {
        let half = try #require(Self.projector.projection(21_097.5))
        let record = try #require(half.record)
        #expect(abs(record.seconds - DemoTrainingHistory.halfMarathonSeconds) < 1)
        let truth = 21_097.5 / (0.965 * DemoTrainingHistory.thresholdSpeed(weeksAgo: 0))
        print("IW_PROJECTION semi", half.realistic, "niveau", half.current, "potentiel", half.potential, "fourchette", half.range, "vérité", truth, "confiance", half.confidence)
        #expect(abs(half.current / truth - 1) < 0.02, "\(half.current) au lieu de \(truth)")
        #expect(half.range.contains(truth))
        #expect(half.potential <= half.ambitious && half.ambitious <= half.realistic)
        #expect(half.current <= half.realistic + 0.001)
        // Plus lent que le record : la raison doit être donnée, sans plafonnement.
        #expect(half.realistic > record.seconds)
        #expect(half.factors.contains { $0.direction == .slower })
    }

    @Test func every_distance_is_ordered_and_explained() throws {
        let all = Self.projector.projections()
        #expect(all.map(\.target) == RaceProjector.targets)
        for (short, long) in zip(all, all.dropFirst()) {
            #expect(short.realistic / short.target < long.realistic / long.target, "l’allure doit ralentir avec la distance")
        }
        for item in all {
            #expect(item.range.lowerBound < item.realistic && item.realistic < item.range.upperBound)
            #expect((0...100).contains(item.confidence))
            #expect(!item.factors.isEmpty && !item.references.isEmpty)
        }
        let marathon = try #require(all.last), half = try #require(all.first { $0.target == 21_097.5 })
        #expect(marathon.realistic > half.realistic * pow(2, 1.07), "le volume doit compter sur marathon")
        #expect(marathon.confidence < half.confidence)
    }

    @Test func calibration_and_threshold_are_plausible() throws {
        let profile = Self.profile
        let speed = try #require(profile.thresholdSpeed)
        print("IW_PROFILE indice", profile.index ?? 0, "±", profile.uncertainty, "seuil", speed, "FC", profile.thresholdHeart ?? 0, profile.basis?.rawValue ?? "-",
              "calage", profile.calibration ?? 0, "pente", profile.enduranceSlope, profile.enduranceSamples, "VC", profile.criticalSpeed ?? "nil", "PC", profile.criticalPower ?? "nil")
        #expect(abs(speed / DemoTrainingHistory.thresholdSpeed(weeksAgo: 0) - 1) < 0.05)
        #expect(profile.calibration != nil)
        #expect((160...180).contains(try #require(profile.thresholdHeart)))
        #expect(try #require(profile.aerobicSpeed) > speed)
    }

    @Test func easy_runs_alone_never_pass_for_maximal_efforts() throws {
        let easy = DigestFixture.digests.filter { digest in
            let plan = DigestFixture.plans[DigestFixture.sessions.firstIndex { $0.id == digest.id }!]
            return plan.kind == .easy || plan.kind == .long
        }
        let profile = PhysiologyProfile(easy, settings: DigestFixture.settings, now: DigestFixture.now)
        #expect(profile.performances.allSatisfy { !$0.isMaximal })
        #expect(profile.calibration == nil && profile.basis == .pulse)
        #expect(profile.uncertainty >= 0.07)
        // Une sortie facile ne doit pas faire croire à un niveau de 6 min/km sur 10 km.
        let ten = try #require(RaceProjector(easy, settings: DigestFixture.settings, now: DigestFixture.now).projection(10_000))
        let slowest = easy.prefix(10).compactMap { $0.efforts.first { $0.target == .meters(10_000) }?.seconds }.min() ?? .infinity
        #expect(ten.current < slowest * 0.95)
        #expect(ten.confidenceLabel == "Faible")
    }

    @Test func without_heart_rate_only_a_floor_is_claimed() {
        let bare = DigestFixture.digests.filter { $0.intent != .race }.map { digest -> SessionDigest in
            var copy = digest
            copy.heartSeconds = [:]
            copy.pulseBands = []
            copy.meanHeart = nil
            for index in copy.efforts.indices {
                copy.efforts[index].context = EffortContext(meanHeart: nil, maxHeart: nil, ascent: nil, descent: nil)
            }
            return copy
        }
        let profile = PhysiologyProfile(bare, settings: DigestFixture.settings, now: DigestFixture.now)
        #expect(profile.basis == .floor)
        #expect(PhysiologyProfile([], settings: DigestFixture.settings, now: DigestFixture.now).index == nil)
        #expect(RaceProjector([], settings: DigestFixture.settings, now: DigestFixture.now).projections().isEmpty)
    }
}

@Suite("Charge d’entraînement")
struct TrainingLoadTests {
    static let load = TrainingLoad(DigestFixture.digests, settings: DigestFixture.settings, now: DigestFixture.now)

    @Test func every_day_is_present_once() throws {
        let days = Self.load.days, calendar = Calendar.current
        let first = try #require(days.first), last = try #require(days.last)
        #expect(last.date == calendar.startOfDay(for: DigestFixture.now))
        #expect(days.count == (calendar.dateComponents([.day], from: first.date, to: last.date).day ?? 0) + 1)
        let sessions = days.reduce(0) { $0 + $1.sessions }
        #expect(sessions == DigestFixture.digests.count)
        let total = days.reduce(0) { $0 + $1.load }
        let expected = DigestFixture.digests.compactMap { $0.trimp(DigestFixture.settings) }.reduce(0, +)
        #expect(abs(total - expected) < 0.001 * expected)
    }

    @Test func steady_training_converges() throws {
        // Midi : deux heures plus tôt reste le même jour, quelle que soit l'heure du test.
        let calendar = Calendar.current, now = calendar.startOfDay(for: DigestFixture.now).addingTimeInterval(12 * 3_600)
        let template = try #require(DigestFixture.digests.first { ($0.trimp(DigestFixture.settings) ?? 0) > 40 })
        let value = try #require(template.trimp(DigestFixture.settings))
        let daily = (0..<200).map { offset -> SessionDigest in
            let start = calendar.date(byAdding: .day, value: -offset, to: now)!.addingTimeInterval(-7_200)
            var copy = SessionDigest(id: UUID(), start: start, end: start.addingTimeInterval(template.activeSeconds),
                                     activeSeconds: template.activeSeconds, meters: template.meters, activity: template.activity)
            copy.heartSeconds = template.heartSeconds
            return copy
        }
        let load = TrainingLoad(daily, settings: DigestFixture.settings, now: now)
        let today = try #require(load.today)
        #expect(abs(today.fatigue - value) < 0.01 * value)
        #expect(abs(today.fitness - value) < 0.02 * value)
        #expect(abs(try #require(load.ratio) - 1) < 0.02)
        #expect(load.monotony == nil, "aucune variation : la monotonie n’est pas définie")
        #expect((load.recoveryHours ?? 99) < 3)
        #expect(load.window(28)?.sessions == 28)
    }

    @Test func sessions_without_heart_rate_are_flagged() throws {
        var digests = DigestFixture.digests
        let index = try #require(digests.indices.filter { digests[$0].isRun && digests[$0].hasReliableHeart }.max { digests[$0].start < digests[$1].start })
        digests[index].heartSeconds = [:]
        let load = TrainingLoad(digests, settings: DigestFixture.settings, now: DigestFixture.now)
        let item = try #require(load.loads[digests[index].id])
        #expect(item.isEstimated && item.value > 0)
        let alone = TrainingLoad([digests[index]], settings: DigestFixture.settings, now: DigestFixture.now)
        #expect(alone.loads.isEmpty && alone.window(365)?.missing == 1)
        #expect(alone.ratio == nil)
    }

    @Test func recovery_follows_the_two_decays() throws {
        let load = Self.load
        let hours = try #require(load.recoveryHours), today = try #require(load.today)
        if today.fatigue > today.fitness {
            let days = hours / 24
            #expect(abs(today.fatigue * exp(-days / 7) - today.fitness * exp(-days / 42)) < 0.01 * today.fitness)
        } else { #expect(hours == 0) }
    }

    @Test func intensity_adds_up() {
        let split = Self.load.intensity
        #expect(abs(split.totalSeconds - split.zoneSeconds.values.reduce(0, +)) < 1)
        #expect(split.seconds[0] > split.seconds[1], "l’historique simulé est surtout facile")
    }
}
