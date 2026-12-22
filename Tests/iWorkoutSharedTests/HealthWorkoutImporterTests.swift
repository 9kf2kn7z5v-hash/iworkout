import Foundation
import Testing
import iWorkoutShared

@Suite("HealthWorkoutImporter")
struct HealthWorkoutImporterTests {

    /// Activité Santé typique : ~3 km en 10 min, tracé GPS rectiligne, FC constante.
    private func make_workout(id: String = "11111111-2222-3333-4444-555555555555") -> HealthWorkout {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let latitudeStep = 3000.0 / 111320.0 / 10.0
        var points: [GPSSample] = []
        for index in 0...10 {
            points.append(GPSSample(
                timestamp: start.addingTimeInterval(Double(index) * 60),
                latitude: 48.85 + latitudeStep * Double(index),
                longitude: 2.35,
                altitude: 30,
                horizontalAccuracy: 7,
                speedMs: 4.5
            ))
        }
        let heartRate: [MetricSample] = (0...600).filter { $0 % 10 == 0 }.map { seconds in
            MetricSample(timestamp: start.addingTimeInterval(TimeInterval(seconds)), value: 150)
        }
        return HealthWorkout(
            id: id,
            startDate: start,
            duration: 600,
            activityTypeName: "Course à pied",
            sourceName: "Apple Watch",
            distanceMeters: 3000,
            avgPaceSecPerKm: 200,
            minHeartRate: 90,
            avgHeartRate: 150,
            maxHeartRate: 175,
            activeEnergyKcal: 300,
            routePoints: points,
            heartRateSamples: heartRate,
            vo2maxMlPerKgMin: 45,
            gpsMeanAccuracyMeters: 7,
            gpsWorstAccuracyMeters: 15,
            vo2maxSampleDate: start.addingTimeInterval(605)
        )
    }

    @Test("Catalogue : courses anciennes incluses sans doublon ni faux détail, vélo exclu")
    func independent_statistics_catalog() {
        let one = make_workout()
        let older = make_workout(id: "22222222-2222-3333-4444-555555555555")
        let nativeID = UUID()
        var native = RunningSession(id: nativeID, startDate: one.startDate, endDate: one.endDate, sourceDevice: "watch")
        native.healthKitUUID = one.id
        native.distanceMeters = 3100
        var cycle = RunningSession(id: UUID(), startDate: one.startDate, endDate: one.endDate, sourceDevice: "watch")
        cycle.activityTypeName = "Cyclisme"
        cycle.distanceMeters = 50000
        let stats = HealthWorkoutImporter.statistics_sessions(local: [native, cycle], summaries: [one, older, older])
        #expect(stats.count == 2)
        #expect(stats.contains { $0.id == nativeID && $0.distanceMeters == 3100 })
        #expect(stats.first(where: { $0.id == UUID(uuidString: older.id) })?.dataSource == "healthkit-summary")
        #expect(stats.first(where: { $0.id == UUID(uuidString: older.id) })?.distanceSamples.isEmpty == true)
    }

    @Test("Import complet : identifiant HealthKit, tracé, FC, zones et VO2max")
    func full_import() {
        let workout = make_workout()
        let zones = HeartRateZones.calculated_zones(age_years: 40)
        if let session = HealthWorkoutImporter.session(from: workout, zones: zones) {
            #expect(session.id == UUID(uuidString: workout.id), "idempotence par identifiant HealthKit")
            #expect(session.sourceDevice == HealthWorkoutImporter.sourceDevice)
            #expect(session.distanceMeters == 3000)
            #expect(session.activeDuration == 600)
            #expect(session.gpsPoints.count == 11)
            #expect(session.heartRateSamples.count == 61)
            #expect(session.avgHeartRate == 150)
            #expect(session.maxHeartRate == 175)
            #expect(session.minHeartRate == 90)
            #expect(!session.zoneSeconds.isEmpty, "temps de zone calculés depuis la courbe FC")
            #expect(session.vo2maxAtDate?.valueMlPerKgMin == 45)
            #expect(!session.paceSamples.isEmpty, "allure instantanée dérivée du tracé GPS")
        } else {
            Issue.record("séance attendue pour une activité avec contenu")
        }
    }

    @Test("Activité sans distance ni tracé → rien à importer (nil)")
    func empty_workout_rejected() {
        var workout = make_workout()
        workout.distanceMeters = nil
        workout.routePoints = []
        #expect(HealthWorkoutImporter.session(from: workout, zones: .defaults) == nil)
    }

    @Test("Identifiant HealthKit invalide → nil")
    func invalid_id_rejected() {
        let workout = make_workout(id: "pas-un-uuid")
        #expect(HealthWorkoutImporter.session(from: workout, zones: .defaults) == nil)
    }

    /// Activité riche (IW-UI-01-C02) : séries complètes + métadonnées.
    private func make_rich_workout() -> HealthWorkout {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var workout = make_workout()
        workout.elevationGainMeters = 120
        workout.elevationLossMeters = 95
        workout.runningSpeedSamples = [
            MetricSample(timestamp: start.addingTimeInterval(60), value: 3.0),
            MetricSample(timestamp: start.addingTimeInterval(300), value: 4.0)
        ]
        workout.powerSamples = [MetricSample(timestamp: start.addingTimeInterval(60), value: 250)]
        workout.strideLengthSamples = [
            MetricSample(timestamp: start.addingTimeInterval(60), value: 1.05),
            MetricSample(timestamp: start.addingTimeInterval(300), value: 1.15)
        ]
        workout.groundContactTimeMsSamples = [MetricSample(timestamp: start.addingTimeInterval(60), value: 240)]
        workout.verticalOscillationCmSamples = [MetricSample(timestamp: start.addingTimeInterval(60), value: 8.5)]
        // Pas cumulés : 900 pas en 600 s → cadence moyenne 90 spm.
        workout.stepCountSamples = (0...10).map {
            MetricSample(timestamp: start.addingTimeInterval(Double($0) * 60), value: Double($0) * 90)
        }
        workout.distanceSamples = [
            MetricSample(timestamp: start, value: 0),
            MetricSample(timestamp: start.addingTimeInterval(600), value: 3000)
        ]
        workout.weatherMetadata = WeatherSnapshot(
            observedAt: start,
            fetchedAt: start,
            latitude: 48.85,
            longitude: 2.35,
            temperatureCelsius: 12,
            apparentTemperatureCelsius: 10,
            humidity: 0.7,
            conditionCode: "clear",
            symbolName: "sun.max",
            source: .healthKitMetadata
        )
        workout.name = "Sortie matinale"
        workout.comment = "Bonne séance"
        return workout
    }

    @Test("Mapping complet : séries, dénivelé HK, pas, cadence dérivée, météo, nom/commentaire")
    func rich_import_mapping() {
        let workout = make_rich_workout()
        if let session = HealthWorkoutImporter.session(from: workout, zones: .defaults) {
            #expect(session.hkElevationAscendedMeters == 120)
            #expect(session.hkElevationDescendedMeters == 95)
            #expect(session.runningSpeedSamples.count == 2)
            #expect(session.powerSamples.count == 1)
            #expect(session.strideLengthSamples.count == 2)
            #expect(session.groundContactTimeMsSamples.first?.value == 240)
            #expect(session.verticalOscillationCmSamples.first?.value == 8.5)
            #expect(session.distanceSamples.last?.value == 3000)
            #expect(session.totalSteps == 900, "total de pas = dernière valeur de la série cumulée")
            #expect(abs((session.avgCadence ?? 0) - 90) < 0.5, "cadence DÉRIVÉE des pas (900 pas / 10 min)")
            #expect(abs((session.avgStepLengthMeters ?? 0) - 1.1) < 0.001)
            #expect(session.weather.count == 1, "météo des métadonnées utilisée en fallback")
            #expect(session.weather.first?.source == .healthKitMetadata)
            #expect(session.name == "Sortie matinale", "nom de la source remplace le nom générique")
            #expect(session.comment == "Bonne séance")
            #expect(session.importerVersion == HealthWorkoutImporter.importerVersion)
        } else {
            Issue.record("séance attendue pour une activité riche")
        }
    }

    @Test("Les séries Santé alimentent les graphiques communs, les absences restent vides")
    func chart_data_from_health_workout() {
        let rich = make_rich_workout()
        guard let session = HealthWorkoutImporter.session(from: rich, zones: .defaults) else {
            Issue.record("Séance riche attendue")
            return
        }
        let charts = SessionChartData.build(session: session, analysis: nil)
        #expect(charts.heartRatePoints.count == rich.heartRateSamples.count)
        #expect(charts.powerPoints.first?.value == 250)
        #expect(charts.strideLengthPoints.count == 2)
        #expect(charts.groundContactMsPoints.first?.value == 240)
        #expect(charts.verticalOscillationCmPoints.first?.value == 8.5)
        #expect(!charts.cadencePoints.isEmpty)
        let sparse = make_workout()
        if let sparseSession = HealthWorkoutImporter.session(from: sparse, zones: .defaults) {
            let empty = SessionChartData.build(session: sparseSession, analysis: nil)
            #expect(empty.powerPoints.isEmpty)
            #expect(empty.strideLengthPoints.isEmpty)
            #expect(empty.groundContactMsPoints.isEmpty)
            #expect(empty.verticalOscillationCmPoints.isEmpty)
        } else {
            Issue.record("Séance partielle attendue")
        }
    }

    @Test("Aperçu d’un ancien import : séries enrichies sans modifier la séance")
    func imported_preview_preserves_original() {
        let rich = make_rich_workout()
        guard var original = HealthWorkoutImporter.session(from: rich, zones: .defaults) else {
            Issue.record("Séance attendue")
            return
        }
        original.powerSamples = []
        let preview = HealthWorkoutImporter.detailed_preview(original, workout: rich)
        #expect(original.powerSamples.isEmpty)
        #expect(preview.powerSamples == rich.powerSamples)
        var other = rich
        other = make_workout(id: "22222222-2222-3333-4444-555555555555")
        #expect(HealthWorkoutImporter.detailed_preview(original, workout: other).powerSamples.isEmpty)
    }

    @Test("Idempotence : deux imports de la même activité → même identifiant, pas de doublon")
    func import_is_idempotent() {
        let workout = make_rich_workout()
        if let first = HealthWorkoutImporter.session(from: workout, zones: .defaults),
           let second = HealthWorkoutImporter.session(from: workout, zones: .defaults) {
            #expect(first.id == second.id)
            var ids: Set<UUID> = []
            ids.insert(first.id)
            ids.insert(second.id)
            #expect(ids.count == 1, "une même activité ne produit qu'un seul identifiant de séance")
        } else {
            Issue.record("séance attendue")
        }
    }

    @Test("Activité sans séries v2 : champs optionnels absents (jamais inventés)")
    func sparse_import_keeps_optionals_nil() {
        let workout = make_workout()
        if let session = HealthWorkoutImporter.session(from: workout, zones: .defaults) {
            #expect(session.hkElevationAscendedMeters == nil)
            #expect(session.runningSpeedSamples.isEmpty)
            #expect(session.totalSteps == nil)
            #expect(session.avgCadence == nil)
            #expect(session.weather.isEmpty)
            #expect(session.name == "Importée depuis Apple Watch", "nom générique conservé sans nom source")
        } else {
            Issue.record("séance attendue")
        }
    }
    @Test func actual_end_and_pause_are_preserved() {
        var workout = make_workout()
        workout.recordedEndDate = workout.startDate.addingTimeInterval(720)
        workout.pauseIntervals = [PauseInterval(start: workout.startDate.addingTimeInterval(200), end: workout.startDate.addingTimeInterval(320))]
        let session = HealthWorkoutImporter.session(from: workout, zones: .defaults)
        #expect(session?.endDate == workout.recordedEndDate)
        #expect(session?.activeDuration == 600)
        #expect(session?.totalDuration == 720)
        #expect(session?.pausedDuration == 120)
        #expect(session?.vo2maxAtDate?.sampleDate == workout.vo2maxSampleDate)
    }

    @Test func undated_vo2max_does_not_invent_measurement_date() {
        var workout = make_workout()
        workout.vo2maxSampleDate = nil
        let session = HealthWorkoutImporter.session(from: workout, zones: .defaults)
        #expect(session?.vo2maxAtDate == nil)
    }
    @Test func energy_import_preserves_measured_total_and_missing_values() {
        var workout = make_workout()
        workout.totalEnergyKcal = 350.25
        var session = HealthWorkoutImporter.session(from: workout, zones: .defaults)
        #expect(session?.activeEnergyKcal == 300)
        #expect(session?.totalEnergyKcal == 350.25)
        workout.totalEnergyKcal = nil
        if var existing = session {
            HealthWorkoutImporter.apply_enrichment(workout: workout, to: &existing)
            session = existing
        }
        #expect(session?.totalEnergyKcal == 350.25)
        #expect(HealthWorkoutImporter.session(from: workout, zones: .defaults)?.totalEnergyKcal == nil)
    }

}
