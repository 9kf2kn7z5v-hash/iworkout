import Foundation
import Testing
import iWorkoutShared

@Suite("Présentation du détail de séance unifié (IW-01-C03)")
struct SessionDetailPresenterTests {

    // MARK: - Fabriques

    /// Tracé d'environ 5 km à allure constante (~2 m/s), altitudes légères.
    private func make_track(points: Int = 250, start: Date) -> [GPSSample] {
        var result: [GPSSample] = []
        var latitude = 48.85
        for index in 0..<points {
            let timestamp = start.addingTimeInterval(TimeInterval(index) * 10)
            let altitude = 35.0 + Double(index % 7) * 1.5
            result.append(GPSSample(
                timestamp: timestamp,
                latitude: latitude,
                longitude: 2.35,
                altitude: altitude,
                horizontalAccuracy: 5,
                speedMs: 2.0
            ))
            latitude += 0.0001796
        }
        return result
    }

    /// Séance iWorkout complète (schéma v2) : tracé, cardio, puissance, cadence,
    /// météo enregistrée et VO2max daté.
    private func make_full_session() -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let track = make_track(start: start)
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(2500), sourceDevice: "watch")
        session.distanceMeters = 5000
        session.activeDuration = 2500
        session.gpsPoints = track
        session.distanceSamples = TrackSeries.cumulative_distance_samples(from: track)
        session.heartRateSamples = (0..<250).map { index in
            MetricSample(timestamp: start.addingTimeInterval(TimeInterval(index) * 10), value: 140.0 + Double(index % 20))
        }
        session.avgHeartRate = 152
        session.maxHeartRate = 176
        session.minHeartRate = 118
        session.avgPower = 300
        session.maxPower = 410
        session.avgCadence = 176
        session.minCadence = 165
        session.avgStepLengthMeters = 1.04
        session.maxSpeedKmh = 19.5
        session.activeEnergyKcal = 480
        session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: 52.3, sampleDate: start.addingTimeInterval(-86400), source: "healthkit")
        let observed = start.addingTimeInterval(120)
        session.weather = [WeatherSnapshot(
            observedAt: observed,
            fetchedAt: observed.addingTimeInterval(30),
            latitude: 48.85,
            longitude: 2.35,
            temperatureCelsius: 12,
            apparentTemperatureCelsius: 10,
            humidity: 0.6,
            windSpeedMs: 3,
            windGustMs: 6,
            windFromDegrees: 270,
            conditionCode: "clear",
            symbolName: "sun.max.fill"
        )]
        return session
    }

    /// Activité importée (source tierce) avec statistiques embarquées et tracé.
    private func make_workout(withRoute: Bool) -> HealthWorkout {
        let start = Date(timeIntervalSince1970: 1_700_100_000)
        let route = withRoute ? make_track(start: start) : []
        return HealthWorkout(
            id: UUID().uuidString,
            startDate: start,
            duration: 2500,
            activityTypeName: "Course en extérieur",
            sourceName: "Exercice",
            distanceMeters: 5000,
            avgPaceSecPerKm: 500,
            minHeartRate: 105,
            avgHeartRate: 149,
            maxHeartRate: 170,
            activeEnergyKcal: 460,
            routePoints: route,
            heartRateSamples: [],
            vo2maxMlPerKgMin: 51.0,
            gpsMeanAccuracyMeters: 8,
            gpsWorstAccuracyMeters: 25
        )
    }

    private func make_enrichment(for workout: HealthWorkout) -> HealthWorkoutEnrichment {
        let end = workout.startDate.addingTimeInterval(workout.duration)
        let route = make_track(start: workout.startDate)
        return HealthWorkoutEnrichment(
            workoutID: workout.id,
            heartRateSamples: (0..<250).map { index in
                MetricSample(timestamp: workout.startDate.addingTimeInterval(TimeInterval(index) * 10), value: 145.0)
            },
            routePoints: route,
            vo2max: VO2maxInfo(valueMlPerKgMin: 51.2, sampleDate: end, source: "healthkit"),
            gpsMeanAccuracyMeters: 7,
            gpsWorstAccuracyMeters: 22,
            enrichedAt: Date()
        )
    }

    private func make_analysis(for session: RunningSession) -> SessionAnalysis {
        let parameters = SessionAnalysisCalculator.Parameters(
            restingHeartRateBpm: 60,
            maxHeartRateBpm: 190,
            trimpGender: .male
        )
        return SessionAnalysisCalculator.compute(session: session, parameters: parameters)
    }

    // MARK: - Séances iWorkout

    @Test("Séance iWorkout complète : valeurs normalisées + provenance iWorkout")
    func full_session_facts() {
        let session = make_full_session()
        let analysis = make_analysis(for: session)
        let weather = SessionDetailPresenter.closest_recorded_observation(session.weather, reference: session.startDate)
        let facts = SessionDetailPresenter.facts(session: session, analysis: analysis, weather: weather, weatherOrigin: .recorded)

        #expect(facts.isIworkoutSession)
        #expect(facts.sourceLabel == "iWorkout")
        #expect(facts.entryID == "session-" + session.id.uuidString)
        #expect(facts.distanceMeters == 5000)
        #expect(facts.activeDuration == 2500)
        #expect(facts.avgPaceSecPerKm != nil)
        #expect(facts.avgSpeedKmh != nil)
        #expect(facts.maxSpeedKmh == 19.5)
        #expect(facts.minHeartRate == 118)
        #expect(facts.avgHeartRate == 152)
        #expect(facts.maxHeartRate == 176)
        #expect(facts.heartRateSamples.count == 250)
        #expect(facts.kilometerSplits != nil)
        let kilometerCount = facts.kilometerSplits?.filter { $0.kind == .kilometer }.count ?? 0
        #expect(kilometerCount >= 4)
        #expect(facts.vo2max?.valueMlPerKgMin == 52.3)
        #expect(facts.cadenceAvgSpm == 176)
        #expect(facts.stepLengthMeters == 1.04)
        #expect(facts.powerAvgW == 300)
        #expect(facts.elevation != nil)
        #expect(facts.weather != nil)
        #expect(facts.weatherOrigin == .recorded)
        #expect(facts.trackPoints.count == 250)
    }

    @Test("Séance vide (données partielles) : indisponibilités explicites, pas de crash")
    func empty_session_facts() {
        let session = RunningSession(id: UUID(), startDate: .now, endDate: .now.addingTimeInterval(10), sourceDevice: "watch")
        let facts = SessionDetailPresenter.facts(session: session, analysis: nil, weather: nil, weatherOrigin: nil)

        #expect(facts.distanceMeters == nil)
        #expect(facts.avgPaceSecPerKm == nil)
        #expect(facts.avgSpeedKmh == nil)
        #expect(facts.maxSpeedKmh == nil)
        #expect(facts.bestKilometerPaceSecPerKm == nil)
        #expect(facts.kilometerSplits == nil)
        #expect(facts.vo2max == nil)
        #expect(facts.heartRateSamples.isEmpty)
        #expect(facts.zoneSeconds.isEmpty)
        #expect(facts.weather == nil)
        #expect(facts.trackPoints.isEmpty)
        if let elevation = facts.elevation {
            #expect(elevation.profile.isEmpty)
        }
    }

    @Test("Sans analyse : meilleur km et altimétrie retombent sur les calculateurs partagés")
    func fallback_calculators_without_analysis() {
        let session = make_full_session()
        let facts = SessionDetailPresenter.facts(session: session, analysis: nil, weather: nil, weatherOrigin: nil)

        #expect(facts.bestKilometerPaceSecPerKm != nil)
        #expect(facts.kilometerSplits == nil)
        if let elevation = facts.elevation {
            #expect(elevation.profile.count >= 2)
            #expect(elevation.positiveElevationM > 0)
        }
    }

    // MARK: - Activités importées

    @Test("Activité importée sans enrichissement : stats embarquées + tracé de base")
    func workout_facts_without_enrichment() {
        let workout = make_workout(withRoute: true)
        let facts = SessionDetailPresenter.facts(workout: workout, enrichment: nil, zones: .defaults, weather: nil, weatherOrigin: nil)

        #expect(facts.isIworkoutSession == false)
        #expect(facts.sourceLabel == "Exercice")
        #expect(facts.entryID == "workout-" + workout.id)
        #expect(facts.distanceMeters == 5000)
        #expect(facts.activeDuration == nil)
        #expect(facts.avgPaceSecPerKm == 500)
        #expect(facts.avgSpeedKmh != nil)
        #expect(facts.maxSpeedKmh != nil)
        #expect(facts.minHeartRate == 105)
        #expect(facts.kilometerSplits != nil)
        let importedKilometerCount = facts.kilometerSplits?.filter { $0.kind == .kilometer }.count ?? 0
        #expect(importedKilometerCount >= 4)
        #expect(facts.vo2max == nil)
        #expect(facts.vo2maxUndatedValue == 51.0)
        #expect(facts.cadenceAvgSpm == nil)
        #expect(facts.powerAvgW == nil)
        #expect(facts.gpsMeanAccuracyMeters == 8)
        #expect(facts.trackPoints.count == 250)
    }

    @Test("Biomécanique importée issue des mesures enrichies")
    func imported_running_metrics() {
        let workout = make_workout(withRoute: true)
        var enrichment = make_enrichment(for: workout)
        var metrics = RunningMetricEnrichment()
        let date = workout.startDate
        metrics.totalSteps = 7500
        metrics.strideLength = [MetricSample(timestamp: date, value: 1.15)]
        metrics.groundContactMs = [MetricSample(timestamp: date, value: 248)]
        metrics.verticalOscillationCm = [MetricSample(timestamp: date, value: 8.6),
                                         MetricSample(timestamp: date, value: .nan)]
        metrics.power = [MetricSample(timestamp: date, value: 230)]
        enrichment.runningMetrics = metrics
        let facts = SessionDetailPresenter.facts(workout: workout, enrichment: enrichment, zones: .defaults, weather: nil, weatherOrigin: nil)
        #expect(facts.stepLengthMeters == 1.15)
        #expect(facts.groundContactMs == 248)
        #expect(facts.verticalOscillationCm == 8.6)
        #expect(facts.powerAvgW == 230)
        #expect(facts.cadenceAvgSpm != nil)
    }

    @Test("Activité importée enrichie : courbe, tracé, VO2max daté et précision Santé")
    func workout_facts_with_enrichment() {
        let workout = make_workout(withRoute: true)
        let enrichment = make_enrichment(for: workout)
        let facts = SessionDetailPresenter.facts(workout: workout, enrichment: enrichment, zones: .defaults, weather: nil, weatherOrigin: nil)

        #expect(facts.heartRateSamples.count == 250)
        #expect(facts.vo2max?.valueMlPerKgMin == 51.2)
        #expect(facts.vo2maxUndatedValue == nil)
        #expect(facts.gpsMeanAccuracyMeters == 7)
        #expect(facts.gpsWorstAccuracyMeters == 22)
        #expect(facts.zoneSeconds.values.reduce(0, +) > 0)
    }

    @Test("Activité sans tracé ni distance : splits et altimétrie indisponibles")
    func workout_without_route() {
        let workout = make_workout(withRoute: false)
        let facts = SessionDetailPresenter.facts(workout: workout, enrichment: nil, zones: .defaults, weather: nil, weatherOrigin: nil)

        #expect(facts.kilometerSplits == nil)
        #expect(facts.bestKilometerPaceSecPerKm == nil)
        #expect(facts.maxSpeedKmh == nil)
        if let elevation = facts.elevation {
            #expect(elevation.profile.isEmpty)
        }
    }

    @Test("Distance absente : le calcul des splits retombe sur la longueur du tracé")
    func imported_splits_use_track_length_when_distance_missing() {
        let workout = make_workout(withRoute: true)
        var withoutDistance = workout
        withoutDistance.distanceMeters = nil
        let facts = SessionDetailPresenter.facts(workout: withoutDistance, enrichment: nil, zones: .defaults, weather: nil, weatherOrigin: nil)
        #expect(facts.kilometerSplits != nil)
        let trackBasedKilometerCount = facts.kilometerSplits?.filter { $0.kind == .kilometer }.count ?? 0
        #expect(trackBasedKilometerCount >= 4)
    }

    // MARK: - Météo

    @Test("Observation enregistrée la plus proche du début de séance")
    func closest_recorded_observation() {
        let reference = Date(timeIntervalSince1970: 1_700_000_000)
        let far = WeatherSnapshot(
            observedAt: reference.addingTimeInterval(-3600),
            fetchedAt: reference,
            latitude: 48.85,
            longitude: 2.35,
            temperatureCelsius: 5,
            apparentTemperatureCelsius: 4,
            humidity: 0.5,
            windSpeedMs: 1,
            windGustMs: 2,
            windFromDegrees: 0,
            conditionCode: "clear",
            symbolName: "sun.max.fill"
        )
        let near = WeatherSnapshot(
            observedAt: reference.addingTimeInterval(90),
            fetchedAt: reference,
            latitude: 48.85,
            longitude: 2.35,
            temperatureCelsius: 12,
            apparentTemperatureCelsius: 10,
            humidity: 0.6,
            windSpeedMs: 3,
            windGustMs: 6,
            windFromDegrees: 270,
            conditionCode: "clear",
            symbolName: "sun.max.fill"
        )
        let closest = SessionDetailPresenter.closest_recorded_observation([far, near], reference: reference)
        #expect(closest?.temperatureCelsius == 12)
        #expect(SessionDetailPresenter.closest_recorded_observation([], reference: reference) == nil)
    }
}
