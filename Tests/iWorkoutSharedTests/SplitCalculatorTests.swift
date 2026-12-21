import Foundation
import Testing
import iWorkoutShared

/// Fabrique de séries temporelles synthétiques pour les tests de segments.
enum SplitTestFactory {

    /// Série de distance cumulée (m) à intervalle régulier, vitesse constante.
    static func distance_series(start: Date, durationSeconds: TimeInterval, speedMs: Double, stepSeconds: TimeInterval = 10) -> [MetricSample] {
        var samples: [MetricSample] = []
        var t: TimeInterval = 0
        while t <= durationSeconds {
            let distance = t * speedMs
            samples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: distance))
            t += stepSeconds
        }
        return samples
    }

    /// Série de FC à 1 Hz sur toute la durée.
    static func heart_rate_series(start: Date, durationSeconds: TimeInterval, bpm: Double) -> [MetricSample] {
        var samples: [MetricSample] = []
        var t: TimeInterval = 0
        while t < durationSeconds {
            samples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: bpm))
            t += 1
        }
        return samples
    }

    /// Série de pas cumulés cohérente avec la vitesse et la longueur de pas.
    static func step_count_series(start: Date, durationSeconds: TimeInterval, speedMs: Double, stepLengthM: Double) -> [MetricSample] {
        var samples: [MetricSample] = []
        var t: TimeInterval = 0
        while t <= durationSeconds {
            let steps = (t * speedMs) / stepLengthM
            samples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: steps))
            t += 10
        }
        return samples
    }

    /// Tracé GPS plat (altitude constante) à intervalle régulier.
    static func flat_track(start: Date, durationSeconds: TimeInterval, speedMs: Double, stepSeconds: TimeInterval = 10, latitude: Double = 48.85, longitude: Double = 2.35) -> [GPSSample] {
        var points: [GPSSample] = []
        var t: TimeInterval = 0
        while t <= durationSeconds {
            // Déplacement vers le nord (~111 133 m par degré de latitude).
            let metersNorth = t * speedMs
            let latitudeDelta = metersNorth / 111_133
            points.append(GPSSample(
                timestamp: start.addingTimeInterval(t),
                latitude: latitude + latitudeDelta,
                longitude: longitude,
                altitude: 40,
                horizontalAccuracy: 5,
                speedMs: speedMs
            ))
            t += stepSeconds
        }
        return points
    }

    /// Input complet : course constante 5 m/s pendant `durationSeconds`.
    static func input(
        start: Date = Date(timeIntervalSince1970: 1_000_000),
        durationSeconds: TimeInterval,
        speedMs: Double = 5,
        pauses: [PauseInterval] = [],
        hrBpm: Double = 150
    ) -> SplitCalculator.Input {
        let distanceSamples = distance_series(start: start, durationSeconds: durationSeconds, speedMs: speedMs)
        let totalDistance = durationSeconds * speedMs
        return SplitCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(durationSeconds),
            pauses: pauses,
            distanceSamples: distanceSamples,
            stepCountSamples: step_count_series(start: start, durationSeconds: durationSeconds, speedMs: speedMs, stepLengthM: 0.8),
            heartRateSamples: heart_rate_series(start: start, durationSeconds: durationSeconds, bpm: hrBpm),
            cadenceSamples: heart_rate_series(start: start, durationSeconds: durationSeconds, bpm: 170),
            powerSamples: [],
            gpsPoints: flat_track(start: start, durationSeconds: durationSeconds, speedMs: speedMs),
            totalDistanceMeters: totalDistance,
            activeDuration: durationSeconds
        )
    }
}

@Suite("SplitCalculator")
struct SplitCalculatorTests {

    @Test("Distance entière : le dernier kilomètre est complet")
    func exact_kilometer() {
        let input = SplitTestFactory.input(durationSeconds: 200)
        let splits = SplitCalculator.compute_kilometer_splits(input)
        #expect(splits.count == 1)
        #expect(splits.first?.kind == .kilometer)
        #expect(splits.first?.distanceM == 1000)
    }

    @Test("Distance déclarée supérieure aux mesures : aucune fraction inventée")
    func incomplete_distance_series() {
        let input = SplitTestFactory.input(durationSeconds: 200)
        let partial = SplitCalculator.Input(startDate: input.startDate, endDate: input.endDate, pauses: [],
            distanceSamples: Array(input.distanceSamples.reversed()), stepCountSamples: [], heartRateSamples: [],
            cadenceSamples: [], powerSamples: [], gpsPoints: [], totalDistanceMeters: 2000, activeDuration: 200)
        let splits = SplitCalculator.compute_kilometer_splits(partial)
        #expect(splits.count == 1)
        #expect(splits.first?.kind == .kilometer)
        #expect(splits.map(\.distanceM).reduce(0, +) == 1000)
    }

    @Test("Splits km : course constante 5 m/s → allure exacte 200 s/km")
    func kilometer_splits_constant_speed() {
        // 440 s à 5 m/s = 2200 m → 2 km complets + fraction finale de 200 m.
        let input = SplitTestFactory.input(durationSeconds: 440)
        let splits = SplitCalculator.compute_kilometer_splits(input)
        #expect(splits.count == 3, "attendu 3 splits, obtenu \(splits.count)")
        if splits.count == 3 {
            let first = splits[0]
            #expect(abs(first.distanceM - 1000) < 0.01)
            #expect(abs(first.activeSeconds - 200) < 0.01)
            #expect(abs(first.elapsedSeconds - 200) < 0.01)
            #expect(first.paceSecPerKm != nil)
            if let pace = first.paceSecPerKm {
                #expect(abs(pace - 200) < 0.5, "allure obtenue : \(pace)")
            }
            #expect(first.speedKmh != nil)
            if let speed = first.speedKmh {
                #expect(abs(speed - 18) < 0.1, "vitesse obtenue : \(speed)")
            }
            #expect(first.kind == .kilometer)
            let last = splits[2]
            #expect(last.kind == .finalPartial)
            #expect(abs(last.distanceM - 200) < 0.01)
        }
    }

    @Test("Splits km : FC moyenne par segment (bornes [début, fin[)")
    func kilometer_splits_heart_rate() {
        // Première moitié 150 bpm, seconde moitié 165 bpm sur 440 s.
        let start = Date(timeIntervalSince1970: 1_000_000)
        var hr: [MetricSample] = []
        var t: TimeInterval = 0
        while t < 440 {
            let bpm: Double
            if t < 220 {
                bpm = 150
            } else {
                bpm = 165
            }
            hr.append(MetricSample(timestamp: start.addingTimeInterval(t), value: bpm))
            t += 1
        }
        var input = SplitTestFactory.input(start: start, durationSeconds: 440)
        input = SplitCalculator.Input(
            startDate: input.startDate,
            endDate: input.endDate,
            pauses: input.pauses,
            distanceSamples: input.distanceSamples,
            stepCountSamples: input.stepCountSamples,
            heartRateSamples: hr,
            cadenceSamples: input.cadenceSamples,
            powerSamples: input.powerSamples,
            gpsPoints: input.gpsPoints,
            totalDistanceMeters: input.totalDistanceMeters,
            activeDuration: input.activeDuration
        )
        let splits = SplitCalculator.compute_kilometer_splits(input)
        #expect(splits.count == 3)
        if splits.count == 3 {
            // Km 1 (t 0-200) : entièrement dans la zone 150 bpm.
            #expect(abs((splits[0].avgHeartRate ?? 0) - 150) < 0.5)
            #expect(splits[0].minHeartRate == 150)
            #expect(splits[0].maxHeartRate == 150)
            // Km 2 (t 200-400) : moitié 150 (t 200-219) puis 165 (t 220-399).
            // Moyenne ≈ (20×150 + 180×165)/200 = 163.5
            #expect(abs((splits[1].avgHeartRate ?? 0) - 163.5) < 1.0)
        }
    }

    @Test("Splits 500 m : 4 tranches égales sur 2 km")
    func half_kilometer_splits() {
        let input = SplitTestFactory.input(durationSeconds: 400) // 2000 m
        let splits = SplitCalculator.compute_half_kilometer_splits(input)
        #expect(splits.count == 4, "attendu 4 splits, obtenu \(splits.count)")
        if splits.count == 4 {
            for split in splits {
                #expect(abs(split.distanceM - 500) < 0.01)
                #expect(abs(split.activeSeconds - 100) < 0.01)
            }
        }
    }

    @Test("Splits 100 m : refusés si densité d'échantillons insuffisante")
    func hundred_meter_splits_density_gate() {
        // 2200 m avec des échantillons tous les 10 s (45 points) : densité ~20,4/km → autorisé.
        let dense = SplitTestFactory.input(durationSeconds: 440)
        let denseSplits = SplitCalculator.compute_hundred_meter_splits(dense)
        #expect(denseSplits.count > 0, "splits 100 m attendus avec densité suffisante")
        // Même distance mais un échantillon toutes les 60 s : densité trop faible → vide.
        let sparseSeries = SplitTestFactory.distance_series(
            start: dense.startDate, durationSeconds: 440, speedMs: 5, stepSeconds: 60
        )
        let sparse = SplitCalculator.Input(
            startDate: dense.startDate,
            endDate: dense.endDate,
            pauses: [],
            distanceSamples: sparseSeries,
            stepCountSamples: [],
            heartRateSamples: [],
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: [],
            totalDistanceMeters: 2200,
            activeDuration: 440
        )
        #expect(SplitCalculator.compute_hundred_meter_splits(sparse).isEmpty)
    }

    @Test("Interpolation : franchissement entre deux échantillons")
    func crossing_interpolation() {
        // Échantillons 0/60/120 m : le seuil 100 m est franchi à t = 10 + 40/60 × 10 ≈ 16,67 s.
        let start = Date(timeIntervalSince1970: 0)
        let series: [MetricSample] = [
            MetricSample(timestamp: start, value: 0),
            MetricSample(timestamp: start.addingTimeInterval(10), value: 60),
            MetricSample(timestamp: start.addingTimeInterval(20), value: 120)
        ]
        let input = SplitCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(20),
            pauses: [],
            distanceSamples: series,
            stepCountSamples: [],
            heartRateSamples: [],
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: [],
            totalDistanceMeters: 120,
            activeDuration: 20
        )
        // Splits 100 m : densité = 3/0,12 km = 25 ≥ 20 → autorisé.
        // Un split complet de 100 m + la fraction finale de 20 m (≥ 10 m).
        let splits = SplitCalculator.compute_hundred_meter_splits(input)
        #expect(splits.count == 2, "attendu 2 splits, obtenu \(splits.count)")
        if splits.count == 2 {
            let first = splits[0]
            #expect(first.kind == .hundredMeter)
            let expectedEnd = 10 + (40.0 / 60.0) * 10
            #expect(abs(first.endWall.timeIntervalSince(start) - expectedEnd) < 0.01, "fin obtenue : \(first.endWall.timeIntervalSince(start))")
            #expect(abs(first.distanceM - 100) < 0.01)
            let final = splits[1]
            #expect(final.kind == .finalPartial)
            #expect(abs(final.distanceM - 20) < 0.01)
        }
    }

    @Test("Pauses : temps actif exclus du calcul d'allure, temps écoulé conservé")
    func splits_with_pause() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        // Course 60 s (300 m), pause 60 s, reprise 140 s (700 m) → 1000 m en 260 s d'horloge, 200 s actives.
        let pauses = [PauseInterval(start: start.addingTimeInterval(60), end: start.addingTimeInterval(120))]
        var distanceSamples: [MetricSample] = []
        var t: TimeInterval = 0
        while t <= 60 {
            distanceSamples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: t * 5))
            t += 10
        }
        t = 120
        while t <= 260 {
            let activeT = t - 60
            distanceSamples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: 300 + (activeT - 60) * 5))
            t += 10
        }
        let input = SplitCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(260),
            pauses: pauses,
            distanceSamples: distanceSamples,
            stepCountSamples: [],
            heartRateSamples: SplitTestFactory.heart_rate_series(start: start, durationSeconds: 260, bpm: 150),
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: [],
            totalDistanceMeters: 1000,
            activeDuration: 200
        )
        let splits = SplitCalculator.compute_kilometer_splits(input)
        #expect(splits.count == 1, "attendu 1 split, obtenu \(splits.count)")
        if let split = splits.first {
            #expect(abs(split.elapsedSeconds - 260) < 0.01, "écoulé obtenu : \(split.elapsedSeconds)")
            #expect(abs(split.activeSeconds - 200) < 0.01, "actif obtenu : \(split.activeSeconds)")
            #expect(split.paceSecPerKm != nil)
            if let pace = split.paceSecPerKm {
                #expect(abs(pace - 200) < 0.5, "allure obtenue : \(pace)")
            }
        }
    }

    @Test("Segments de blocs actifs : un segment par période entre pauses")
    func active_block_splits() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let pauses = [PauseInterval(start: start.addingTimeInterval(60), end: start.addingTimeInterval(120))]
        var distanceSamples: [MetricSample] = []
        var t: TimeInterval = 0
        while t <= 60 {
            distanceSamples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: t * 5))
            t += 10
        }
        t = 120
        while t <= 260 {
            let activeT = t - 60
            distanceSamples.append(MetricSample(timestamp: start.addingTimeInterval(t), value: 300 + (activeT - 60) * 5))
            t += 10
        }
        let input = SplitCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(260),
            pauses: pauses,
            distanceSamples: distanceSamples,
            stepCountSamples: [],
            heartRateSamples: [],
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: [],
            totalDistanceMeters: 1000,
            activeDuration: 200
        )
        let blocks = SplitCalculator.compute_active_block_splits(input)
        #expect(blocks.count == 2, "attendu 2 blocs, obtenu \(blocks.count)")
        if blocks.count == 2 {
            #expect(abs(blocks[0].distanceM - 300) < 1.0, "bloc 1 : \(blocks[0].distanceM)")
            #expect(abs(blocks[0].elapsedSeconds - 60) < 0.01)
            #expect(abs(blocks[1].distanceM - 700) < 1.0, "bloc 2 : \(blocks[1].distanceM)")
            #expect(abs(blocks[1].elapsedSeconds - 140) < 0.01)
        }
    }

    @Test("Pas interpolés par split : 1250 pas / km à 0,8 m de pas")
    func splits_steps_interpolation() {
        let input = SplitTestFactory.input(durationSeconds: 400) // 2000 m
        let splits = SplitCalculator.compute_kilometer_splits(input)
        #expect(splits.count == 2)
        if let first = splits.first {
            #expect(first.steps != nil)
            if let steps = first.steps {
                #expect(abs(steps - 1250) < 5, "pas obtenus : \(steps)")
            }
            #expect(first.avgStepLengthM != nil)
            if let stepLength = first.avgStepLengthM {
                #expect(abs(stepLength - 0.8) < 0.01, "longueur de pas obtenue : \(stepLength)")
            }
        }
    }

    @Test("Dénivelé par split : terrain plat → gains nuls")
    func splits_elevation_flat() {
        let input = SplitTestFactory.input(durationSeconds: 400)
        let splits = SplitCalculator.compute_kilometer_splits(input)
        if let first = splits.first {
            #expect(first.elevationGainM != nil)
            #expect(abs(first.elevationGainM ?? -1) < 0.01)
            #expect(abs(first.elevationLossM ?? -1) < 0.01)
        }
    }

    @Test("Une montée traversant une frontière kilométrique est répartie sans perte")
    func elevation_crossing_split_boundary() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let base = SplitTestFactory.input(start: start, durationSeconds: 400)
        let track = [(180.0, 40.0), (220.0, 60.0), (240.0, 60.0)].map { item in
            GPSSample(timestamp: start.addingTimeInterval(item.0), latitude: 48.85 + item.0 / 100_000,
                      longitude: 2.35, altitude: item.1, horizontalAccuracy: 5, speedMs: 5)
        }
        let input = SplitCalculator.Input(startDate: start, endDate: base.endDate, pauses: [],
            distanceSamples: base.distanceSamples, stepCountSamples: [], heartRateSamples: [],
            cadenceSamples: [], powerSamples: [], gpsPoints: track, totalDistanceMeters: 2000, activeDuration: 400)
        let splits = SplitCalculator.compute_kilometer_splits(input)
        let report = ElevationAnalyzer.compute(points: track)
        #expect(splits.count == 2)
        #expect(splits.first?.elevationGainM == 10)
        #expect(splits.last?.elevationGainM == 10)
        #expect(splits.compactMap(\.elevationGainM).reduce(0, +) == report.positiveElevationM)
    }

    @Test("Les métriques instantanées invalides ou pendant une pause ne contaminent pas le split")
    func invalid_and_paused_samples() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let base = SplitTestFactory.input(start: start, durationSeconds: 200)
        let hr = [(0.0, 140.0), (10.0, Double.nan), (25.0, 200.0), (40.0, 160.0), (50.0, -1.0)].map {
            MetricSample(timestamp: start.addingTimeInterval($0.0), value: $0.1)
        }
        let input = SplitCalculator.Input(startDate: start, endDate: base.endDate,
            pauses: [PauseInterval(start: start.addingTimeInterval(20), end: start.addingTimeInterval(30))],
            distanceSamples: base.distanceSamples, stepCountSamples: [], heartRateSamples: hr,
            cadenceSamples: [], powerSamples: [], gpsPoints: [], totalDistanceMeters: 1000, activeDuration: 190)
        let split = SplitCalculator.compute_kilometer_splits(input).first
        #expect(split?.avgHeartRate == 150)
        #expect(split?.minHeartRate == 140)
        #expect(split?.maxHeartRate == 160)
    }

    @Test("Pas de splits sans série de distance (anciennes séances)")
    func splits_without_distance_series() {
        let start = Date(timeIntervalSince1970: 0)
        let input = SplitCalculator.Input(
            startDate: start,
            endDate: start.addingTimeInterval(600),
            pauses: [],
            distanceSamples: [],
            stepCountSamples: [],
            heartRateSamples: [],
            cadenceSamples: [],
            powerSamples: [],
            gpsPoints: [],
            totalDistanceMeters: 5000,
            activeDuration: 600
        )
        #expect(SplitCalculator.compute_kilometer_splits(input).isEmpty)
        #expect(SplitCalculator.compute_half_kilometer_splits(input).isEmpty)
    }
}
