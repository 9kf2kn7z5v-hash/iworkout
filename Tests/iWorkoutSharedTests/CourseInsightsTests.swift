import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Relief, vent, boucles et effort du partenaire")
struct CourseInsightsTests {
    /// Ligne vers le nord, un point tous les 111 m environ.
    private func line(_ count: Int, _ height: (Double) -> Double?) -> [CoursePin] {
        (0..<count).map { CoursePin(48 + Double($0) / 1000, 2, elevation: height(Double($0) * 111.195)) }
    }
    private func plan(_ pins: [CoursePin], strategy: CoursePlan.Strategy = .even, splits: [Double] = []) throws -> CoursePlan {
        try #require(CoursePlan(title: "", pins: pins, distance: 0, seconds: 1800, strategy: strategy, splits: splits))
    }

    @Test func climbAndDescent() throws {
        // Plat 1 km, montée de 50 m sur 1 km, plat, puis descente de 50 m sur 1 km.
        let course = try plan(line(46) { m in
            m < 1000 ? 100 : m < 2000 ? 100 + (m - 1000) * 0.05 : m < 3000 ? 150 : m < 4000 ? 150 - (m - 3000) * 0.05 : 100
        })
        let profile = try #require(CourseProfile(course))
        #expect(abs(profile.ascent - 50) < 3)
        #expect(abs(profile.descent - 50) < 3)
        #expect(abs(profile.steepestClimb - 0.05) < 0.004)
        #expect(abs(profile.uphillMeters - 1000) < 150)
        #expect(profile.climbs.count == 1)
        #expect(profile.equivalentMeters > course.total)
        #expect(abs(profile.equivalent(from: 0, to: course.total) - profile.equivalentMeters) < 0.01)
        let ahead = try #require(profile.nextClimb(after: 500))
        #expect(!ahead.started && abs(ahead.distance - 500) < 120)
        let inside = try #require(profile.nextClimb(after: 1500))
        #expect(inside.started && abs(inside.remainingGain - 25) < 4)
        #expect(profile.nextClimb(after: 3500) == nil)
    }

    @Test func missingHeightsGiveNoProfile() throws {
        #expect(CourseProfile(try plan(line(20) { $0 < 1500 ? 10 : nil })) == nil)
    }

    @Test func smallNoiseIsNotClimbing() throws {
        let profile = try #require(CourseProfile(try plan(line(60) { Int($0 / 111) % 2 == 0 ? 100 : 101 })))
        #expect(profile.ascent == 0)
        #expect(profile.climbs.isEmpty)
    }

    @Test func customStrategyKeepsHeights() throws {
        let course = try plan(line(21) { 100 + $0 * 0.02 }, strategy: .custom, splits: [300, 310, 320])
        #expect(course.pins.allSatisfy { $0.elevation != nil })
        #expect(CourseProfile(course) != nil)
    }

    @Test func windSides() throws {
        // Aller vers le nord puis retour : vent du nord de face à l'aller, de dos au retour.
        let out = line(20) { _ in nil }
        let wind = try #require(CourseWind(try plan(out + out.dropLast().reversed()), from: 0))
        let front = wind.meters[.front] ?? 0, back = wind.meters[.back] ?? 0
        #expect(abs(front - back) < 1)
        #expect(wind.headwindHalves.second < 1)
        #expect(!wind.reversalHelps)
        let against = try #require(CourseWind(try plan(out), from: 0))
        #expect(against.reversalHelps)
        #expect(abs((against.longestHeadwind?.upperBound ?? 0) - against.meters[.front]!) < 1)
    }

    @Test func loopsCloseAndLoseSpurs() throws {
        let start = CoursePin(48.85, 2.35)
        let steps = try #require(LoopPlanner.waypoints(from: start, meters: 10_000, heading: 40, scale: 1))
        #expect(steps.first == steps.last)
        // Quatre cordes d'un cercle de 10 km : environ 9 km.
        #expect(abs(LoopPlanner.length(steps) - 9_003) < 40)
        let a = CoursePin(48, 2), b = CoursePin(48.001, 2), end = CoursePin(48.001, 2.001), far = CoursePin(48.001, 2.002), c = CoursePin(48.002, 2)
        #expect(LoopPlanner.withoutSpurs([a, b, end, far, end, b, c]) == [a, b, c])
        #expect(LoopPlanner.waypoints(from: CoursePin(85, 0), meters: 5000, heading: 0) == nil)
    }

    @Test func partnerLogAndEffort() throws {
        var log = PartnerLog()
        for m in stride(from: 0.0, through: 900, by: 10) { log.add(along: m, lead: 0) }
        #expect(log.lastKilometer == nil)
        for m in stride(from: 910.0, through: 2500, by: 10) { log.add(along: m, lead: -(m - 900) / 100) }
        #expect(abs((log.lastKilometer ?? 0) + 10) < 0.3)

        let course = try #require(CoursePlan(title: "", pins: [], distance: 10_000, seconds: 3000, strategy: .even))
        func effort(_ elapsed: Double) -> PartnerEffort? {
            PartnerEffort(course, progress: course.progress(distance: 5000, elapsed: elapsed, location: nil), elapsed: elapsed, profile: nil)
        }
        #expect(effort(1500)?.level == .steady)
        #expect(effort(1400)?.level == .easy)
        #expect(effort(1550)?.level == .hard)
        #expect(effort(3100)?.level == .unlikely)
        #expect(abs((effort(1550)?.required ?? 0) - 290) < 0.01)
    }

    @Test func hillAheadRaisesRequiredEffort() throws {
        let course = try plan(line(46) { $0 < 2500 ? 100 : 100 + ($0 - 2500) * 0.05 })
        let profile = try #require(CourseProfile(course)), middle = course.total / 2
        let progress = course.progress(distance: middle, elapsed: 900, location: nil)
        let hilly = try #require(PartnerEffort(course, progress: progress, elapsed: 900, profile: profile))
        let flat = try #require(PartnerEffort(course, progress: progress, elapsed: 900, profile: nil))
        #expect(hilly.change < flat.change - 10)
    }

    @Test func terrainIsAppliedAlongTheCourse() throws {
        let pins = line(10) { _ in nil }
        let marks = TerrainService.positions(pins)
        #expect(marks.count == 18)
        #expect(abs(marks.last!.pin.latitude - pins.last!.latitude) < 1e-9)
        let filled = try #require(TerrainService.apply(marks.map { $0.meters / 10 }, marks: marks.map(\.meters), to: pins))
        #expect(abs(filled[5].elevation! - 55.6) < 0.1)
        #expect(TerrainService.parse(Data(#"{"elevation":[12.0,null]}"#.utf8)) == nil)
        #expect(TerrainService.parse(Data(#"{"elevation":[12.0,13]}"#.utf8)) == [12, 13])
        #expect(TerrainService.url([pins[0]])?.absoluteString.hasSuffix("latitude=48.00000&longitude=2.00000") == true)
    }

    @Test func needs() {
        #expect(CourseNeeds.water(seconds: 1800, temperature: nil) == nil)
        #expect(CourseNeeds.water(seconds: 7200, temperature: 25)?.lowerBound == 1.2)
        #expect(CourseNeeds.carbohydrates(seconds: 3000) == nil)
        #expect(CourseNeeds.carbohydrates(seconds: 7200) == 60...120)
        #expect(CourseNeeds(meters: 10_000, equivalentMeters: nil, runs: [], projections: []).usualSeconds == nil)
    }

    @Test func officialRaceWindow() throws {
        // 2 km lents, 5 km rapides, 2 km lents.
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(2 * 420 + 5 * 240 + 2 * 420), sourceDevice: "")
        var time = 0.0
        session.distanceSamples = [.init(timestamp: start, value: 0)] + (1...90).map { step in
            time += (step <= 20 || step > 70) ? 42 : 24
            return .init(timestamp: start.addingTimeInterval(time), value: Double(step) * 100)
        }
        session.distanceMeters = 9000
        let found = try #require(EditDistanceAxis(session: session).fastest(5000))
        #expect(abs(found.duration - 1200) < 0.5)
        #expect(abs(found.start.timeIntervalSince(start) - 840) < 0.5)
        #expect(EditDistanceAxis(session: session).fastest(10_000) == nil)
    }

    @Test func wayBack() throws {
        let back = try #require(WayBack(from: CoursePin(48.01, 2), to: CoursePin(48, 2)))
        #expect(abs(back.meters - 1112) < 2)
        #expect(abs(back.bearing - 180) < 0.1)
        #expect(WayBack(from: CoursePin(48, 2), to: CoursePin(48, 2)) == nil)
    }
}
