import Foundation
import Testing
@testable import iWorkoutShared

@Suite("FC de repos et FC maximale tirées des mesures")
struct HeartProfileTests {
    static let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func run(_ daysAgo: Double, _ heart: [Int: Double]) -> SessionDigest {
        let start = Self.now.addingTimeInterval(-daysAgo * 86_400)
        var digest = SessionDigest(id: UUID(), start: start, end: start.addingTimeInterval(1_800), activeSeconds: 1_800, meters: 5_000, activity: "Course")
        digest.heartSeconds = heart
        return digest
    }
    private func nights(_ values: [Double]) -> [WellnessDay] {
        values.enumerated().map { WellnessDay(day: Self.now.addingTimeInterval(-Double($0.offset + 1) * 86_400), restingHeart: $0.element) }
    }

    @Test("Repos : médiane de 28 jours, insensible à une mauvaise nuit et aux mesures anciennes")
    func resting() {
        let recent = nights([49, 48, 50, 49, 90] + Array(repeating: 49, count: 23) + Array(repeating: 70, count: 60))
        let value = HeartProfile([], wellness: recent, ageYears: nil, now: Self.now).resting
        #expect(value?.bpm == 49)
        #expect((27...28).contains(value?.days ?? 0))
        #expect(HeartProfile([], wellness: nights([49, 48, 50, 49]), ageYears: nil, now: Self.now).resting == nil)
    }

    @Test("Maximum : tenu 30 secondes, sur deux ans, sans pic isolé")
    func maximum() {
        let hard = run(100, [150: 1_500, 183: 20, 184: 25, 190: 4])
        let next = run(20, [150: 1_500, 182: 60])
        #expect(HeartProfile([hard, next], wellness: [], ageYears: 35, now: Self.now).maximum == .measured(bpm: 183, session: hard.id, date: hard.start))
        // Capteur calé sur la cadence : une seule séance bien au-dessus des autres.
        let wrong = run(5, [205: 120])
        #expect(HeartProfile([wrong, next], wellness: [], ageYears: 35, now: Self.now).maximum?.bpm == 182)
        let old = run(900, [195: 60])
        #expect(HeartProfile([old, hard, next], wellness: [], ageYears: 35, now: Self.now).maximum?.bpm == 183)
    }

    @Test("Maximum : l'âge remplace des séances trop faciles, et rien n'est inventé sans mesure")
    func age() {
        let easy = run(3, [140: 1_800])
        #expect(HeartProfile([easy], wellness: [], ageYears: 40, now: Self.now).maximum == .age(bpm: 180, years: 40, highest: 140))
        #expect(HeartProfile([easy], wellness: [], ageYears: nil, now: Self.now).maximum == nil)
        #expect(HeartProfile([], wellness: [], ageYears: nil, now: Self.now).maximum == nil)
    }

    @Test("Les réglages suivent les mesures, sauf en mode manuel")
    func applied() throws {
        let profile = HeartProfile([run(3, [184: 60])], wellness: nights(Array(repeating: 49, count: 10)), ageYears: 35, now: Self.now)
        let updated = try #require(profile.applied(to: AppSettings()))
        #expect(updated.restingHeartRateBpm == 49 && updated.maxHeartRateBpm == 184)
        #expect(profile.applied(to: updated) == nil)
        var near = updated
        near.restingHeartRateBpm = 50
        #expect(profile.applied(to: near) == nil, "Un battement d'écart ne relance aucun calcul")
        var manual = AppSettings()
        manual.manualHeartProfile = true
        manual.birthYear = 1985
        #expect(profile.applied(to: manual) == nil)
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(manual))
        #expect(read.manualHeartProfile == true)
        #expect(read.birthYear == 1985)
    }
}
