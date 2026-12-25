import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Cache des activités Santé")
struct WorkoutDetailCacheTests {
    private func workout(_ index: Int, ended: Date = Date(timeIntervalSinceNow: -10 * 86_400)) -> HealthWorkout {
        let source = DigestFixture.sessions[index]
        let shift = ended.timeIntervalSince(source.endDate)
        func moved(_ samples: [MetricSample]) -> [MetricSample] { samples.map { MetricSample(timestamp: $0.timestamp.addingTimeInterval(shift), value: $0.value) } }
        var result = HealthWorkout(id: source.id.uuidString, startDate: source.startDate.addingTimeInterval(shift), duration: source.activeDuration,
                                   activityTypeName: "Course", sourceName: "Test", distanceMeters: source.distanceMeters, avgPaceSecPerKm: nil,
                                   minHeartRate: nil, avgHeartRate: source.avgHeartRate, maxHeartRate: source.maxHeartRate, activeEnergyKcal: 400,
                                   routePoints: source.gpsPoints, heartRateSamples: moved(source.heartRateSamples), vo2maxMlPerKgMin: nil,
                                   gpsMeanAccuracyMeters: 5, gpsWorstAccuracyMeters: 9, powerSamples: moved(source.powerSamples),
                                   distanceSamples: moved(source.distanceSamples), recordedEndDate: ended)
        result.activeEnergyIntervals = [EnergyInterval(start: result.startDate, end: ended, kilocalories: 400)]
        result.isIndoor = false
        return result
    }

    private func complete(_ workout: HealthWorkout) -> WorkoutReading { WorkoutReading(workout: workout, loaded: Set(WorkoutSection.allCases)) }

    @Test func content_is_identical_after_a_round_trip() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workouts-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = workout(3)
        await WorkoutDetailCache(directory: folder).store(complete(source))
        let hit = try #require(await WorkoutDetailCache(directory: folder).reading(id: source.id))
        #expect(hit.reading.workout == source)
        #expect(!hit.isProvisional && hit.reading.isComplete)
        #expect(await WorkoutDetailCache(directory: folder).reading(id: UUID().uuidString) == nil)
    }

    @Test func partial_or_failed_readings_are_not_kept() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workouts-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = WorkoutDetailCache(directory: folder)
        let source = workout(2)
        await cache.store(WorkoutReading(workout: source, loaded: [.heart]))
        await cache.store(WorkoutReading(workout: source, loaded: Set(WorkoutSection.allCases).subtracting([.route]), failed: [.route]))
        #expect(await cache.reading(id: source.id) == nil)
    }

    @Test func a_recent_workout_is_marked_provisional() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workouts-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = WorkoutDetailCache(directory: folder)
        let source = workout(1, ended: Date(timeIntervalSinceNow: -3_600))
        await cache.store(complete(source))
        #expect(try #require(await cache.reading(id: source.id)).isProvisional)
    }

    @Test func the_oldest_files_are_removed_beyond_the_limit() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workouts-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = WorkoutDetailCache(directory: folder, diskLimit: 250_000, memoryLimit: 1)
        for index in 0..<8 {
            await cache.store(complete(workout(index)))
            try? await Task.sleep(for: .milliseconds(12))
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        #expect(files.count < 8 && !files.isEmpty)
        await cache.releaseMemory()
        #expect(await cache.reading(id: workout(7).id) != nil, "La dernière activité consultée reste disponible.")
    }

    @Test func damaged_series_are_ignored() {
        #expect(PackedSeries.samples(Data([1, 2, 3])).isEmpty)
        #expect(PackedSeries.points(Data(count: 8 * 5)).isEmpty)
        #expect(PackedSeries.samples(Data()).isEmpty)
    }
}
