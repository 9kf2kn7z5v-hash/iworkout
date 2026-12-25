import Foundation
import Testing
import iWorkoutShared

@Suite("Parcours et partenaire")
struct CoursePlanTests {
    @Test func paceUnits() {
        #expect(abs(UnitConversion.sec_per_mile(from_sec_per_km: 300) - 482.8032) < 0.0001)
    }
    @Test func nonfiniteGraphValues() {
        let p = MetricChartPoint(id: 1, elapsedSeconds: 100, km: 0.5, value: .nan)
        #expect(MetricChartSeries.segments([p], axis: .distance).isEmpty)
        #expect(MetricChartSeries.segments([p], axis: .time).isEmpty)
    }
    @Test func exactBudget() throws {
        for strategy in [CoursePlan.Strategy.even, .faster, .slower] {
            let plan = try #require(CoursePlan(title: "", pins: [], distance: 21097.5, seconds: 5700, strategy: strategy))
            #expect(abs(plan.duration - 5700) < 0.001)
            #expect(abs(plan.position(at: plan.time(at: 12780.2)) - 12780.2) < 0.01)
            if strategy == .faster { #expect(plan.time(at: plan.total / 2) > 2850) }
            if strategy == .slower { #expect(plan.time(at: plan.total / 2) < 2850) }
        }
        let custom = try #require(CoursePlan(title: "", pins: [], distance: 2300, seconds: 1000, strategy: .custom, splits: [300,320,280]))
        #expect(custom.time(at: 1000) == 300)
        #expect(custom.duration == 704)
        let progress = custom.progress(distance: 1000, elapsed: 290, location: nil)
        #expect(progress.leadSeconds == 10)
        #expect(progress.remaining == 1300)
        #expect(progress.leadMeters > 0)
    }
    @Test func runAgainstPast() throws {
        let pins = [CoursePin(48,2,elapsed: 0),CoursePin(48.01,2,elapsed: 300),CoursePin(48,2,elapsed: 580)]
        let plan = try #require(CoursePlan(title: "Boucle", pins: pins, distance: 0, seconds: 1, strategy: .past))
        #expect(plan.time(at: plan.total / 2) == 300)
        let runner = plan.progress(distance: 1667, elapsed: 450, location: CoursePin(48.005,2))
        #expect(abs(runner.leadSeconds + 10) < 0.1)
        #expect((runner.deviation ?? 100) < 1)
        #expect(plan.matches(plan))
        let encoded = try JSONEncoder().encode(ActiveCourse(plan))
        #expect(ActiveCourse.read(encoded)?.plan == plan)
        #expect(ActiveCourse.read(Data()) == nil)
    }
    @Test func interchange() throws {
        let points = [CoursePin(46,1,elevation: 50), CoursePin(46.01,1,elevation: 52)]
        let plan = try #require(CoursePlan(title: "A",pins: points,distance: 0,seconds: 180,strategy: .grade))
        for xml in [CourseFile.gpx(points),CourseFile.tcx(plan)] {
            let restored = try CourseFile.read(data: Data(xml.utf8))
            #expect(restored == points)
        }
        #expect(throws: CourseFile.Failure.self) { try CourseFile.read(data: Data("<gpx><trkpt lat='98' lon='1'/></gpx>".utf8)) }
        #expect(CoursePlan(title: "",pins: [points[0],points[0]],distance: 0,seconds: 5,strategy: .even) == nil)
        #expect(CoursePlan(title: "",pins: [],distance: .nan,seconds: 5,strategy: .even) == nil)
    }
}
