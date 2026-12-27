import Foundation
import Testing
import iWorkoutShared

@Suite("StrideAnalyzer")
struct StrideAnalyzerTests {

    @Test("Pas : 1000 m à 0,8 m de pas → 1250 pas, foulée = 2 pas")
    func steps_from_distance_and_length() {
        let lengths: [MetricSample] = (0..<100).map { index in
            MetricSample(timestamp: Date(timeIntervalSince1970: Double(index)), value: 0.8)
        }
        let input = StrideAnalyzer.Input(
            distanceMeters: 1000,
            activeDuration: 600,
            cadenceSamples: [],
            stepLengthSamples: lengths,
            kilometerSplits: []
        )
        let report = StrideAnalyzer.compute(input)
        #expect(report.totalSteps != nil)
        if let steps = report.totalSteps {
            #expect(abs(steps - 1250) < 0.01, "pas obtenus : \(steps)")
        }
        #expect(abs((report.avgStepLengthM ?? 0) - 0.8) < 0.001)
        #expect(abs((report.avgStrideLengthM ?? 0) - 1.6) < 0.001, "foulée complète = 2 × pas")
        if let strides = report.totalStrides {
            #expect(abs(strides - 625) < 0.01)
        }
    }

    @Test("Cadence : 1250 pas sur 10 min → 125 spm")
    func cadence_average() {
        let cadences: [MetricSample] = (0..<100).map { index in
            MetricSample(timestamp: Date(timeIntervalSince1970: Double(index * 6)), value: 125)
        }
        let input = StrideAnalyzer.Input(
            distanceMeters: 1000,
            activeDuration: 600,
            cadenceSamples: cadences,
            stepLengthSamples: [],
            kilometerSplits: []
        )
        let report = StrideAnalyzer.compute(input)
        #expect(abs((report.avgCadenceSpm ?? 0) - 125) < 0.001)
        #expect(abs((report.maxCadenceSpm ?? 0) - 125) < 0.001)
        #expect(abs((report.minCadenceSpm ?? 0) - 125) < 0.001)
    }

    @Test("Cohérence distance/cadence/durée/longueur de pas")
    func consistency_distance_cadence_length() {
        // 1000 m en 600 s à 125 spm → 1250 pas → longueur 0,8 m → vitesse 1,6667 m/s.
        let speedMs = 1000.0 / 600.0
        #expect(abs(speedMs - 1.6667) < 0.001, "vitesse obtenue : \(speedMs)")
        let stepsFromCadence = 125.0 * (600.0 / 60.0)
        #expect(abs(stepsFromCadence - 1250) < 0.001)
        let stepLength = 1000.0 / stepsFromCadence
        #expect(abs(stepLength - 0.8) < 0.001)
        // Relation : longueur de pas = vitesse (m/s) × 60 / cadence (pas/min).
        let stepLengthFromFormula = speedMs * 60.0 / 125.0
        #expect(abs(stepLengthFromFormula - 0.8) < 0.001)
    }

    @Test("Pas sans longueur de pas : intégration temporelle de la cadence (125 spm constant)")
    func steps_from_cadence_fallback() {
        // 100 échantillons à 6 s d'intervalle = 99 intervalles × 125 × 6/60 = 1237,5 pas.
        let cadences: [MetricSample] = (0..<100).map { index in
            MetricSample(timestamp: Date(timeIntervalSince1970: Double(index * 6)), value: 125)
        }
        let input = StrideAnalyzer.Input(
            distanceMeters: 1000,
            activeDuration: 600,
            cadenceSamples: cadences,
            stepLengthSamples: [],
            kilometerSplits: []
        )
        let report = StrideAnalyzer.compute(input)
        #expect(report.totalSteps != nil)
        if let steps = report.totalSteps {
            #expect(abs(steps - 1237.5) < 0.01, "pas obtenus : \(steps)")
        }
        #expect(report.avgStepLengthM == nil, "longueur de pas jamais inventée")
        #expect(report.trace.limitations?.contains("intégration") == true)
    }

    @Test("Longueur de pas présente → priorité sur le repli cadence")
    func step_length_takes_precedence_over_cadence() {
        let lengths: [MetricSample] = (0..<10).map { index in
            MetricSample(timestamp: Date(timeIntervalSince1970: Double(index * 60)), value: 0.8)
        }
        let cadences: [MetricSample] = (0..<10).map { index in
            MetricSample(timestamp: Date(timeIntervalSince1970: Double(index * 60)), value: 125)
        }
        let input = StrideAnalyzer.Input(
            distanceMeters: 1000,
            activeDuration: 600,
            cadenceSamples: cadences,
            stepLengthSamples: lengths,
            kilometerSplits: []
        )
        let report = StrideAnalyzer.compute(input)
        #expect(abs((report.totalSteps ?? 0) - 1250) < 0.01, "distance / longueur de pas")
        #expect(report.trace.limitations?.contains("intégration") == false)
    }

    @Test("Sans données → fiabilité nulle, champs nil")
    func empty_input() {
        let input = StrideAnalyzer.Input(
            distanceMeters: 0,
            activeDuration: 0,
            cadenceSamples: [],
            stepLengthSamples: [],
            kilometerSplits: []
        )
        let report = StrideAnalyzer.compute(input)
        #expect(report.totalSteps == nil)
        #expect(report.avgCadenceSpm == nil)
        #expect(report.trace.reliability == .none)
    }
    @Test("Le nombre de pas mesuré prime sur la longueur moyenne du pas")
    func measured_steps_take_priority() {
        let input = StrideAnalyzer.Input(distanceMeters: 1000, activeDuration: 300,
            cadenceSamples: [], stepLengthSamples: [], kilometerSplits: [], measuredSteps: 1200)
        let report = StrideAnalyzer.compute(input)
        #expect(report.totalSteps == 1200)
        #expect(report.totalStrides == 600)
        #expect(abs((report.avgStepLengthM ?? 0) - 1000.0 / 1200) < 0.0001)
    }
    @Test("Une poignée de mesures de cadence ne permet pas de déduire le total des pas")
    func incomplete_cadence_coverage() {
        let start = Date(timeIntervalSince1970: 1000)
        let samples = [
            MetricSample(timestamp: start, value: 160),
            MetricSample(timestamp: start.addingTimeInterval(10), value: 160),
            MetricSample(timestamp: start.addingTimeInterval(600), value: 160)
        ]
        let report = StrideAnalyzer.compute(.init(distanceMeters: 2000, activeDuration: 600,
            cadenceSamples: samples, stepLengthSamples: [], kilometerSplits: []))
        #expect(report.totalSteps == nil)
        #expect(report.trace.coveredSeconds == 10)
    }
}

@Suite("ElevationAnalyzer")
struct ElevationAnalyzerTests {

    /// Tracé avec altitudes imposées (pas de bruit GPS artificiel).
    private func points(elevations: [Double], startLat: Double = 48.85, startLon: Double = 2.35) -> [GPSSample] {
        var result: [GPSSample] = []
        for (index, elevation) in elevations.enumerated() {
            // ~100 m entre deux points vers le nord.
            let latitudeDelta = Double(index) * 100.0 / 111_133
            let sample = GPSSample(
                timestamp: Date(timeIntervalSince1970: Double(index) * 10),
                latitude: startLat + latitudeDelta,
                longitude: startLon,
                altitude: elevation,
                horizontalAccuracy: 5,
                speedMs: 10
            )
            result.append(sample)
        }
        return result
    }

    @Test("Montée régulière : dénivelé positif exact")
    func steady_climb() {
        // 50, 60, 70, 80 m : gains 10 + 10 + 10 = 30 m.
        let report = ElevationAnalyzer.compute(points: points(elevations: [50, 60, 70, 80]))
        #expect(abs(report.positiveElevationM - 30) < 0.01, "gain obtenu : \(report.positiveElevationM)")
        #expect(abs(report.negativeElevationM) < 0.01)
        #expect(abs((report.startElevationM ?? 0) - 50) < 0.01)
        #expect(abs((report.endElevationM ?? 0) - 80) < 0.01)
        #expect(abs((report.netElevationM ?? 0) - 30) < 0.01)
        #expect(abs((report.minElevationM ?? 0) - 50) < 0.01)
        #expect(abs((report.maxElevationM ?? 0) - 80) < 0.01)
    }

    @Test("Bruit sous le deadband (±2 m) : non comptabilisé")
    func noise_below_deadband() {
        // Oscillations de ±1 m autour de 50 m : aucun gain/perte.
        let report = ElevationAnalyzer.compute(points: points(elevations: [50, 51, 49, 50, 51, 49]))
        #expect(abs(report.positiveElevationM) < 0.01, "gain obtenu : \(report.positiveElevationM)")
        #expect(abs(report.negativeElevationM) < 0.01, "perte obtenue : \(report.negativeElevationM)")
    }

    @Test("Descente : dénivelé négatif")
    func steady_descent() {
        let report = ElevationAnalyzer.compute(points: points(elevations: [80, 70, 60]))
        #expect(abs(report.negativeElevationM - 20) < 0.01)
        #expect(abs(report.positiveElevationM) < 0.01)
        #expect(report.maxDownhillSlope != nil)
        #expect((report.maxDownhillSlope ?? 0) < 0)
    }

    @Test("Pentes : montée > 2 % catégorisée en montée")
    func slope_categories() {
        // ~100 m horizontaux entre points, gain 10 m → pente 10 % > 2 %.
        let report = ElevationAnalyzer.compute(points: points(elevations: [50, 60, 70]))
        #expect(report.uphillDistanceM > 0, "distance en montée attendue")
        #expect(abs((report.maxUphillSlope ?? 0) - 0.10) < 0.01, "pente max obtenue : \(report.maxUphillSlope ?? -1)")
    }

    @Test("Terrain plat et altitude bruitée : pas de fausse côte raide")
    func noisy_flat_track() {
        // Un point toutes les secondes, tous les 3 m, avec une erreur d'altitude de ±1 m.
        let track = (0..<600).map { index in
            GPSSample(timestamp: Date(timeIntervalSince1970: Double(index)), latitude: 48.85 + Double(index) * 3 / 111_195, longitude: 2,
                      altitude: 50 + sin(Double(index) * 2.4), horizontalAccuracy: 5, speedMs: 3)
        }
        let report = ElevationAnalyzer.compute(points: track)
        #expect((report.maxUphillSlope ?? 0) < 0.03 && (report.maxDownhillSlope ?? 0) > -0.03)
        #expect(report.flatDistanceM > 0.95 * (report.flatDistanceM + report.uphillDistanceM + report.downhillDistanceM))
    }

    @Test("Profil décimé : bornes conservées, nombre borné")
    func profile_downsampling() {
        let elevations = (0..<500).map { 40.0 + Double($0) * 0.1 }
        let report = ElevationAnalyzer.compute(points: points(elevations: elevations))
        #expect(!report.profile.isEmpty)
        #expect(report.profile.count <= 200, "profil obtenu : \(report.profile.count) points")
        #expect(abs(report.profile.first!.distanceAlongTrackM) < 0.01)
        let lastProfile = report.profile.last!
        let lastPoint = 499 * 100.0
        // Tolérance relative 0,2 % : la fabrique convertit degrés→mètres avec une
        // constante moyenne, le Haversine réel varie légèrement avec la latitude.
        #expect(abs(lastProfile.distanceAlongTrackM - lastPoint) < lastPoint * 0.002, "fin du profil : \(lastProfile.distanceAlongTrackM)")
    }

    @Test("Dénivelé : ne pas interpoler une altitude non mesurée")
    func invalid_vertical_accuracy() {
        let track = points(elevations: [0, 500, 10])
        let bad = GPSSample(timestamp: track[1].timestamp, latitude: track[1].latitude, longitude: track[1].longitude, altitude: 500, horizontalAccuracy: 5, speedMs: 3, verticalAccuracy: -1)
        let report = ElevationAnalyzer.compute(points: [track[0], bad, track[2]], hkAscendedMeters: 12)
        #expect(report.positiveElevationM == 12)
        #expect(report.positiveElevationAvailable == true)
        #expect(report.negativeElevationAvailable == false)
        #expect(report.maxElevationM == 10)
        #expect(report.uphillDistanceM == 0)
    }

    @Test("Dénivelé : un trou GPS ne crée pas une montée fictive")
    func altitude_gap_is_not_interpolated() {
        let track = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 48.85, longitude: 2, altitude: 0, horizontalAccuracy: 5, speedMs: 3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 120), latitude: 48.851, longitude: 2, altitude: 100, horizontalAccuracy: 5, speedMs: 3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 130), latitude: 48.852, longitude: 2, altitude: 110, horizontalAccuracy: 5, speedMs: 3)
        ]
        let report = ElevationAnalyzer.compute(points: track)
        #expect(report.positiveElevationM == 10)
        #expect(report.meanSlope == nil)
        #expect(report.positiveElevationAvailable == true)
    }

    @Test("Dénivelé HealthKit seul : disponibilité distincte par sens")
    func only_healthkit_elevation() {
        let report = ElevationAnalyzer.compute(points: [], hkDescendedMeters: 25)
        #expect(report.negativeElevationM == 25)
        #expect(report.negativeElevationAvailable == true)
        #expect(report.positiveElevationAvailable == false)
        #expect(report.trace.reliability == .low)
    }

    @Test("Tracé vide → rapport à zéro, fiabilité nulle")
    func empty_track() {
        let report = ElevationAnalyzer.compute(points: [])
        #expect(report.positiveElevationM == 0)
        #expect(report.minElevationM == nil)
        #expect(report.trace.reliability == .none)
    }
}

@Suite("WindRelativeMath")
struct WindRelativeMathTests {

    @Test("Vent de face : vent du nord, coureur vers le nord")
    func headwind() {
        let result = WindRelativeMath.relative_wind(
            wind_speed_mps: 10,
            wind_from_degrees: 0,     // vent venant du nord
            runner_heading_degrees: 0 // coureur vers le nord
        )
        #expect(abs(result.alongMs - (-10)) < 0.001, "composante longitudinale : \(result.alongMs)")
        #expect(abs(result.crossMs) < 0.001)
        #expect(result.label == "vent de face")
    }

    @Test("Vent favorable : vent du sud, coureur vers le nord")
    func tailwind() {
        let result = WindRelativeMath.relative_wind(
            wind_speed_mps: 10,
            wind_from_degrees: 180,
            runner_heading_degrees: 0
        )
        #expect(abs(result.alongMs - 10) < 0.001, "composante longitudinale : \(result.alongMs)")
        #expect(result.label == "vent dans le dos")
    }

    @Test("Vent latéral : vent d'est, coureur vers le nord → pousse à gauche")
    func crosswind_from_east() {
        let result = WindRelativeMath.relative_wind(
            wind_speed_mps: 10,
            wind_from_degrees: 90,
            runner_heading_degrees: 0
        )
        #expect(abs(result.alongMs) < 0.001)
        #expect(abs(result.crossMs - (-10)) < 0.001, "composante latérale : \(result.crossMs)")
        #expect(result.label == "vent latéral (vient de la droite)")
    }

    @Test("Vent nul : composantes nulles")
    func zero_wind() {
        let result = WindRelativeMath.relative_wind(
            wind_speed_mps: 0,
            wind_from_degrees: 45,
            runner_heading_degrees: 0
        )
        #expect(result.alongMs == 0)
        #expect(result.crossMs == 0)
        #expect(result.label == "vent nul")
    }

    @Test("Angles cardinaux 0/90/180/270 : cohérence des composantes")
    func cardinal_angles() {
        // Coureur vers l'est (90°). Vent de l'ouest (270°) → souffle vers l'est → favorable.
        let eastTail = WindRelativeMath.relative_wind(wind_speed_mps: 8, wind_from_degrees: 270, runner_heading_degrees: 90)
        #expect(abs(eastTail.alongMs - 8) < 0.001)
        // Vent d'est (90°) → souffle vers l'ouest → de face.
        let eastHead = WindRelativeMath.relative_wind(wind_speed_mps: 8, wind_from_degrees: 90, runner_heading_degrees: 90)
        #expect(abs(eastHead.alongMs - (-8)) < 0.001)
        // Vent du sud (180°) → souffle vers le nord : pour un coureur face à l'est,
        // le nord est à sa gauche → pousse à gauche (cross négatif).
        let south = WindRelativeMath.relative_wind(wind_speed_mps: 8, wind_from_degrees: 180, runner_heading_degrees: 90)
        #expect(abs(south.alongMs) < 0.001)
        #expect(abs(south.crossMs - (-8)) < 0.001, "latérale : \(south.crossMs)")
        // Vent du nord (0°) → souffle vers le sud : pousse à droite (cross positif).
        let north = WindRelativeMath.relative_wind(wind_speed_mps: 8, wind_from_degrees: 0, runner_heading_degrees: 90)
        #expect(abs(north.crossMs - 8) < 0.001, "latérale : \(north.crossMs)")
    }

    @Test("Cap de segment : déplacement nord → 0°, est → 90°")
    func segment_heading() {
        let northPoints = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 48.85, longitude: 2.35, altitude: 0, horizontalAccuracy: 5, speedMs: 5),
            GPSSample(timestamp: Date(timeIntervalSince1970: 60), latitude: 48.851, longitude: 2.35, altitude: 0, horizontalAccuracy: 5, speedMs: 5)
        ]
        let northHeading = WindRelativeMath.segment_heading_degrees(points: northPoints)
        #expect(northHeading != nil)
        if let northHeading {
            #expect(abs(northHeading - 0) < 1, "cap nord obtenu : \(northHeading)")
        }
        let eastPoints = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 48.85, longitude: 2.35, altitude: 0, horizontalAccuracy: 5, speedMs: 5),
            GPSSample(timestamp: Date(timeIntervalSince1970: 60), latitude: 48.85, longitude: 2.351, altitude: 0, horizontalAccuracy: 5, speedMs: 5)
        ]
        let eastHeading = WindRelativeMath.segment_heading_degrees(points: eastPoints)
        #expect(eastHeading != nil)
        if let eastHeading {
            #expect(abs(eastHeading - 90) < 1, "cap est obtenu : \(eastHeading)")
        }
        #expect(WindRelativeMath.segment_heading_degrees(points: []) == nil)
    }
}

@Suite("BatteryMath")
struct BatteryMathTests {

    @Test("Départ 100 %, arrivée 90 %, 2 h → perte 10 %, soit 5 %/h")
    func consumption_basic() {
        let report = BatteryMath.report(
            startPercent: 100, endPercent: 90,
            chargingAtStart: false, chargingAtEnd: false,
            durationSeconds: 7200
        )
        #expect(abs((report.deltaPercent ?? 0) - 10) < 0.001)
        #expect(abs((report.consumptionPerHour ?? 0) - 5) < 0.001)
        #expect(report.wasCharging == false)
    }

    @Test("Batterie finale supérieure (charge ou autre cause) → delta négative")
    func battery_gained() {
        let report = BatteryMath.report(
            startPercent: 50, endPercent: 60,
            chargingAtStart: false, chargingAtEnd: true,
            durationSeconds: 3600
        )
        #expect(abs((report.deltaPercent ?? 0) - (-10)) < 0.001)
        #expect(report.wasCharging == true)
    }

    @Test("Durée nulle → consommation horaire nil")
    func zero_duration() {
        let report = BatteryMath.report(
            startPercent: 90, endPercent: 85,
            chargingAtStart: false, chargingAtEnd: false,
            durationSeconds: 0
        )
        #expect(abs((report.deltaPercent ?? 0) - 5) < 0.001)
        #expect(report.consumptionPerHour == nil)
    }

    @Test("Valeurs manquantes → nil, jamais inventées")
    func missing_values() {
        let report = BatteryMath.report(
            startPercent: nil, endPercent: 85,
            chargingAtStart: false, chargingAtEnd: false,
            durationSeconds: 3600
        )
        #expect(report.deltaPercent == nil)
        #expect(report.consumptionPerHour == nil)
        #expect(report.startPercent == nil)
    }
}

@Suite("IW fiabilité — météo historique")
struct HistoricalWindTests {
    @Test func archive_download_date_is_not_observation_date() {
        let start = Date(timeIntervalSince1970: 1000)
        let snapshot = WeatherSnapshot(observedAt: start, fetchedAt: start.addingTimeInterval(86400),
            latitude: 48, longitude: 2, temperatureCelsius: 12, apparentTemperatureCelsius: 12,
            windSpeedMs: 5, windFromDegrees: 0, conditionCode: "clear", symbolName: "sun.max", source: .openMeteoArchive)
        let points = (0...3).map { index in
            GPSSample(timestamp: start.addingTimeInterval(Double(index * 10)), latitude: 48 + Double(index) * 0.0001,
                      longitude: 2, altitude: 0, horizontalAccuracy: 5, speedMs: 1)
        }
        let report = WindReportCalculator.compute(weather: [snapshot], gpsPoints: points)
        #expect(report?.samples.first?.timestamp == start)
        #expect(report?.samples.first?.runnerHeadingDegrees != nil)
        #expect(abs((report?.samples.first?.alongMs ?? 0) + 5) < 0.01)
    }
}

@Suite("Vent relatif et axes")
struct WindAndAxisTests {
    @Test("La provenance du vent est exprimée par rapport au cap")
    func relative_direction() {
        #expect(WindRelativeMath.relative_from_degrees(wind_from: 10, runner_heading: 350) == 20)
        #expect(WindRelativeMath.relative_from_degrees(wind_from: 270, runner_heading: 90) == 180)
        #expect(WindRelativeMath.relative_from_degrees(wind_from: .nan, runner_heading: 0) == nil)
    }

    @Test("Aucun cap déduit sans position récente")
    func missing_heading() {
        #expect(WindRelativeMath.recent_runner_heading(points: [], now: Date()) == nil)
    }

    @Test("Les graduations incluent la fin de chaque distance")
    func final_tick() {
        for total in [0.7, 5.0, 10.0, 10.6, 21.1] {
            let ticks = WorkoutChartTicks.values(total: total, distance: true)
            #expect(ticks.first == 0)
            #expect(ticks.last == total)
            #expect(ticks == ticks.sorted())
        }
    }
}
