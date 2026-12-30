#if DEBUG
import Foundation

/// Jeu de séances de vérification visuelle (simulateur, builds Debug uniquement).
/// Semé exclusivement en mode vérification (`--demo-sessions seed`) : le
/// magasin est remplacé par 5 séances déterministes (4 complètes réparties
/// sur plusieurs mois + 1 partielle) afin de capturer les écrans avec un
/// contenu représentatif. L'app en production ne reçoit jamais cet argument
/// et, en build Release, ce fichier n'est pas compilé du tout : les fixtures
/// sont strictement isolées des builds de production et des données réelles.
public enum DemoSessionSeeder {

    /// Identifiants fixes : le semis est reproductible à chaque exécution.
    private static let sessionIDs: [String] = [
        "CCCC0001-0000-0000-0000-000000000001",
        "CCCC0001-0000-0000-0000-000000000002",
        "CCCC0001-0000-0000-0000-000000000003",
        "CCCC0001-0000-0000-0000-000000000004",
        "CCCC0001-0000-0000-0000-000000000005",
        "CCCC0001-0000-0000-0000-000000000006"
    ]

    /// Zones de référence des séances semées (bornes identiques aux réglages par défaut).
    private static let zones: [HeartRateZone] = [
        HeartRateZone(index: 1, name: "Récupération", upperBoundBpm: 120),
        HeartRateZone(index: 2, name: "Endurance", upperBoundBpm: 140),
        HeartRateZone(index: 3, name: "Aérobie", upperBoundBpm: 158),
        HeartRateZone(index: 4, name: "Seuil", upperBoundBpm: 172),
        HeartRateZone(index: 5, name: "Maximal", upperBoundBpm: 220)
    ]

    /// Centre du tracé (boucle autour d'un parc, coordonnées de test).
    private static let centerLat = 48.8566
    private static let centerLon = 2.3522
    private static let metersPerDegreeLat = 111_320.0
    private static let metersPerDegreeLon = 75_400.0

    /// Sème le jeu de test si le mode vérification et l'argument sont présents
    /// (les conditions sont transmises par l'app : lecture des arguments de
    /// lancement isolée de ce module).
    /// Refusé hors du dossier de vérification : le semis remplace tout le magasin.
    public static func seed_if_requested(demoMode: Bool, sessionsSeed: Bool, history: Bool = false, store: SessionStore) {
        guard demoMode, StorageLocation.isIsolated else { return }
        store.forget_deletions()
        if history {
            seed_history(store: store)
        } else if sessionsSeed {
            // Ce jeu remplace l'historique simulé : sans son marqueur, il sera régénéré à la prochaine demande.
            let files = (try? FileManager.default.contentsOfDirectory(at: StorageLocation.support, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("history-v") { try? FileManager.default.removeItem(at: file) }
            seed(store: store)
        }
    }

    /// Historique simulé de quinze mois ; régénéré une fois par jour au plus.
    private static func seed_history(store: SessionStore) {
        let marker = StorageLocation.support.appendingPathComponent("history-v2-\(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        for session in store.load_all() { store.delete(id: session.id) }
        let sessions = DemoTrainingHistory.sessions()
        DispatchQueue.concurrentPerform(iterations: sessions.count) { index in
            try? store.save(sessions[index])
        }
        for session in strength_sessions() { try? store.save(session) }
        try? Data().write(to: marker)
    }

    /// Six séances de musculation, du haut puis du bas du corps, avec des charges qui montent.
    public static func strength_sessions(now: Date = Date()) -> [RunningSession] {
        let plans: [(days: Int, muscles: [Muscle])] = [(1, [.chest, .shoulders, .triceps]), (3, [.quads, .hamstrings, .calves]), (8, [.chest, .triceps]),
                                                      (12, [.back, .biceps]), (15, [.chest, .shoulders]), (17, [.quads, .glutes, .abs])]
        let loads: [Muscle: Double] = [.chest: 50, .shoulders: 16, .triceps: 25, .back: 45, .biceps: 14, .quads: 80, .hamstrings: 40, .calves: 60, .glutes: 70, .abs: 0]
        return plans.enumerated().map { index, plan in
            let start = Calendar.current.startOfDay(for: now).addingTimeInterval(-Double(plan.days) * 86_400 + 18 * 3600)
            var log = StrengthLog(muscles: plan.muscles), clock = start.addingTimeInterval(240)
            for muscle in plan.muscles {
                log.choose(muscle)
                for set in 0..<4 {
                    log.begin(at: clock)
                    clock += 38 + Double(set * 3)
                    let kilos = loads[muscle, default: 0] - Double(index / 2) * 2.5 + (set == 3 ? 2.5 : 0)
                    log.finish(at: clock, reps: muscle == .abs ? 20 : 12 - set, kilos: loads[muscle] == 0 ? nil : kilos)
                    clock += 95 + Double(set * 8)
                }
            }
            let end = clock.addingTimeInterval(120), closed = log.closed(at: end)
            let heart = sample_series(start: start, end: end, period: 5) { step in
                let date = start.addingTimeInterval(Double(step) * 5)
                let last = closed.sets.last { ($0.start ?? end) <= date }
                guard let last, let from = last.start, let to = last.end else { return 92 + 4 * sin(Double(step) / 5) }
                let level = date <= to ? 108 + 34 * date.timeIntervalSince(from) / to.timeIntervalSince(from) : 104 + 38 * exp(-date.timeIntervalSince(to) / 45)
                return level + 2 * sin(Double(step))
            }
            var session = RunningSession(id: UUID(uuidString: "CCCC0002-0000-0000-0000-00000000000\(index + 1)")!, startDate: start, endDate: end, sourceDevice: "watch")
            session.activityTypeName = "Renforcement musculaire"
            session.locationTypeName = "Intérieur"
            session.totalDuration = end.timeIntervalSince(start)
            session.activeDuration = session.totalDuration
            session.heartRateSamples = heart
            session.avgHeartRate = RunningMath.mean(heart.map(\.value))
            session.maxHeartRate = heart.map(\.value).max()
            session.minHeartRate = heart.map(\.value).min()
            session.heartRateZones = HeartRateZones(zones: zones)
            session.zoneSeconds = zone_seconds(from: heart)
            session.activeEnergyKcal = session.activeDuration / 60 * 6.5
            session.dataSource = "watch"
            session.strength = closed
            return session
        }
    }

    /// Remplace le contenu du magasin par le jeu de séances de test.
    public static func seed(store: SessionStore) {
        for session in store.load_all() {
            store.delete(id: session.id)
        }
        let now = Date()
        var index = 0
        for idString in sessionIDs {
            let id = UUID(uuidString: idString)!
            var session: RunningSession
            if index == 0 {
                session = make_full_session(id: id, startOffset: -2 * 3600, name: "Sortie boucle du matin", intent: .endurance)
            } else if index == 1 {
                session = make_partial_session(id: id, startOffset: -26 * 3600, name: "Course coupée (batterie)")
            } else if index == 2 {
                session = make_full_session(id: id, startOffset: -6 * 86_400, name: "Entraînement aérobie", intent: .threshold)
            } else if index == 3 {
                session = make_full_session(id: id, startOffset: -35 * 86_400, name: "Longue sortie hebdo", intent: .endurance)
            } else if index == 4 {
                session = make_full_session(id: id, startOffset: -70 * 86_400, name: "Préparation début d'année", intent: .free)
            } else {
                // IW-UI-01-C02 : course de référence ~13 km (la plus récente :
                // ouverte en premier par --demo-screen detail).
                session = make_long_run_session(id: id, startOffset: -1 * 3600)
            }
            do {
                try store.save(session)
            } catch {
                // Échec de persistance : la séance de test n'est pas semée.
            }
            index += 1
        }
        _ = now
    }

    // MARK: - Tracés

    /// Boucle elliptique avec ondulation : points GPS toutes les 2 s.
    private static func loop_points(start: Date, durationSeconds: TimeInterval, aLat: Double, bLon: Double, wobble: Double) -> [GPSSample] {
        let count = Int(durationSeconds / 2) + 1
        var result: [GPSSample] = []
        for i in 0..<count {
            let t = start.addingTimeInterval(Double(i) * 2)
            let phase = Double(i) / Double(count - 1) * 2.0 * Double.pi
            let lat = centerLat + aLat * sin(phase) + wobble * sin(5.0 * phase)
            let lon = centerLon + bLon * cos(phase) + wobble * 0.8 * cos(4.0 * phase)
            let altitude = 38.0 + 6.0 * sin(2.0 * phase) + 2.0 * sin(7.0 * phase)
            result.append(GPSSample(timestamp: t, latitude: lat, longitude: lon, altitude: altitude, horizontalAccuracy: 5.5, speedMs: 3.2))
        }
        return result
    }

    /// Trajet quasi droit avec une courbure ; points toutes les 2 s.
    private static func straight_points(start: Date, durationSeconds: TimeInterval, bend: Double) -> [GPSSample] {
        let count = Int(durationSeconds / 2) + 1
        var result: [GPSSample] = []
        for i in 0..<count {
            let t = start.addingTimeInterval(Double(i) * 2)
            let d = Double(i) / Double(count - 1)
            let lat = centerLat + d * 0.026
            let lon = centerLon + sin(d * Double.pi * bend) * 0.004
            let altitude = 36.0 + 3.0 * sin(d * 6.0)
            result.append(GPSSample(timestamp: t, latitude: lat, longitude: lon, altitude: altitude, horizontalAccuracy: 8.0, speedMs: 3.0))
        }
        return result
    }

    /// Distance cumulée (m) entre points successifs.
    private static func cumulative_distances(_ points: [GPSSample]) -> [Double] {
        var result: [Double] = [0]
        for i in 1..<points.count {
            let dx = (points[i].longitude - points[i - 1].longitude) * metersPerDegreeLon
            let dy = (points[i].latitude - points[i - 1].latitude) * metersPerDegreeLat
            let step = sqrt(dx * dx + dy * dy)
            result.append(result[result.count - 1] + step)
        }
        return result
    }

    /// Interpole la distance cumulée à un instant (le tracé avance toutes les 2 s).
    private static func distance_at(_ date: Date, start: Date, cumulative: [Double]) -> Double {
        let fraction = date.timeIntervalSince(start) / 2.0
        let lower = Int(fraction)
        let upper = min(lower + 1, cumulative.count - 1)
        let clampedLower = max(0, min(lower, cumulative.count - 1))
        let frac = fraction - Double(clampedLower)
        return cumulative[clampedLower] + (cumulative[upper] - cumulative[clampedLower]) * frac
    }

    /// Série d'échantillons toutes les `period` secondes.
    private static func sample_series(start: Date, end: Date, period: TimeInterval, value: (Int) -> Double) -> [MetricSample] {
        var result: [MetricSample] = []
        var index = 0
        var t = start
        while t <= end {
            result.append(MetricSample(timestamp: t, value: value(index)))
            t = start.addingTimeInterval(Double(index + 1) * period)
            index += 1
        }
        return result
    }

    /// Secondes passées dans chaque zone (bornes supérieures croissantes).
    private static func zone_seconds(from heartRate: [MetricSample]) -> [Int: TimeInterval] {
        let bounds = zones.map { $0.upperBoundBpm }
        var result: [Int: TimeInterval] = [:]
        for sample in heartRate {
            var zone = 5
            for (i, bound) in bounds.enumerated() {
                if sample.value <= bound {
                    zone = i + 1
                    break
                }
            }
            result[zone] = (result[zone] ?? 0) + 5.0
        }
        return result
    }

    // MARK: - Séances

    /// Séance complète : GPS, FC, puissance, cadence, allure, distance,
    /// météo, batterie, médias et qualité GPS.
    private static func make_full_session(id: UUID, startOffset: TimeInterval, name: String, intent: SessionIntent) -> RunningSession {
        let duration: TimeInterval = 3120
        let start = Date().addingTimeInterval(startOffset)
        let end = start.addingTimeInterval(duration)
        let points = loop_points(start: start, durationSeconds: duration, aLat: 0.0135, bLon: 0.0195, wobble: 0.0006)
        let cumulative = cumulative_distances(points)
        let totalMeters = cumulative[cumulative.count - 1]

        let heartRate = sample_series(start: start, end: end, period: 5) { i in
            146.0 + 10.0 * sin(Double(i) / 22.0) + 4.0 * sin(Double(i) / 7.0) + 6.0 * Double(i) / 600.0
        }
        let power = sample_series(start: start, end: end, period: 5) { i in
            let v = 3.1 + 0.35 * sin(Double(i) / 15.0)
            return 175.0 + v * 22.0 + 6.0 * sin(Double(i) / 5.0)
        }
        let cadence = sample_series(start: start, end: end, period: 5) { i in
            171.0 + 3.0 * sin(Double(i) / 18.0)
        }
        // Allure en s/km = 1000 m / vitesse (m/s) ; la vitesse oscille autour de 3,1 m/s (~11 km/h).
        let pace = sample_series(start: start, end: end, period: 5) { i in
            1000.0 / (3.1 + 0.35 * sin(Double(i) / 15.0))
        }
        let distance = heartRate.map { sample in
            MetricSample(timestamp: sample.timestamp, value: distance_at(sample.timestamp, start: start, cumulative: cumulative))
        }
        // Pas cumulés (compteur d'intervalle intégré) : ~1,02 m par pas.
        let stepTotal = totalMeters / 1.02
        let steps = sample_series(start: start, end: end, period: 60) { i in
            stepTotal * Double(i + 1) / Double(Int(duration / 60))
        }
        let strides = sample_series(start: start, end: end, period: 5) { i in
            1.02 + 0.02 * sin(Double(i) / 18.0)
        }

        let values = heartRate.map { $0.value }
        let meanHR = values.reduce(0, +) / Double(values.count)

        var session = RunningSession(id: id, startDate: start, endDate: end, sourceDevice: "watch")
        session.totalDuration = duration
        session.activeDuration = duration
        session.distanceMeters = totalMeters
        session.gpsPoints = points
        session.rejectedPointCount = 4
        session.heartRateSamples = heartRate
        session.powerSamples = power
        session.cadenceSamples = cadence
        session.paceSamples = pace
        session.avgHeartRate = meanHR
        session.maxHeartRate = values.max()
        session.minHeartRate = values.min()
        session.startHeartRate = values.first
        session.endHeartRate = values.last
        let powerValues = power.map { $0.value }
        session.avgPower = powerValues.reduce(0, +) / Double(powerValues.count)
        session.maxPower = powerValues.max()
        session.avgCadence = 171
        session.maxCadence = 178
        session.minCadence = 165
        session.activeEnergyKcal = totalMeters / 1000.0 * 62.0
        session.totalEnergyKcal = totalMeters / 1000.0 * 74.0
        session.zoneSeconds = zone_seconds(from: heartRate)
        session.heartRateZones = HeartRateZones(zones: zones)
        let weatherTime = start.addingTimeInterval(duration / 2)
        session.weather = [WeatherSnapshot(
            observedAt: weatherTime,
            fetchedAt: weatherTime.addingTimeInterval(30),
            latitude: centerLat,
            longitude: centerLon,
            temperatureCelsius: 9.5,
            apparentTemperatureCelsius: 7.0,
            humidity: 0.78,
            windSpeedMs: 4.2,
            windGustMs: 7.5,
            windFromDegrees: 250.0,
            conditionCode: "cloudy",
            symbolName: "cloud.fill",
            uvIndex: 1.0,
            pressureHpa: 1014.0,
            precipitationIntensityMmH: 0.0
        )]
        session.name = name
        session.intent = intent
        session.appVersion = "1.0.0"
        session.dataSource = "watch"
        session.distanceSamples = distance
        session.stepCountSamples = steps
        session.strideLengthSamples = strides
        session.totalSteps = totalMeters / 1.02
        session.avgStepLengthMeters = 1.02
        session.deviceInfo = DeviceInfo(
            watchModel: "Apple Watch Series 7 45mm",
            watchOSVersion: "26.6.1",
            phoneModel: nil,
            phoneOSVersion: nil,
            appVersion: "1.0.0",
            appBuild: "1",
            gpsSource: "watch",
            externalSensorsDetected: false
        )
        session.connectivitySamples = [ConnectivitySample(
            timestamp: end.addingTimeInterval(-60),
            wifiConnected: true,
            cellularConnected: false,
            internetAvailable: true,
            watchLinkReachable: true,
            pathDescription: nil
        )]
        session.watchBatteryStart = BatteryReading(percent: 84, isCharging: false, timestamp: start)
        session.watchBatteryEnd = BatteryReading(percent: 51, isCharging: false, timestamp: end)
        session.phoneBatteryStart = BatteryReading(percent: 92, isCharging: false, timestamp: start)
        session.phoneBatteryEnd = BatteryReading(percent: 78, isCharging: false, timestamp: end)
        session.mediaEvents = [(300.0, 540.0, "Titre A", "Artiste A", "music"), (540, 760, "Titre B", "Artiste B", "music"), (900, 1_000, nil, nil, "unknown"), (1_005, 2_100, nil, nil, "unknown")].map {
            MediaEvent(observedAt: start + $0.0, endedAt: start + $0.1, title: $0.2, artist: $0.3, album: nil, mediaKind: $0.4, playState: "playing",
                       source: ($0.2 == nil ? NowPlaying.Source.otherOnPhone : .music).rawValue, reliabilityNote: "Écoute simulée.")
        }
        session.gpsQuality = GPSQualityReport(
            validPointCount: points.count,
            rejectedPointCount: 4,
            meanAccuracy: 5.5,
            medianAccuracy: 5.0,
            worstAccuracy: 12.0,
            interruptionCount: 0,
            longestGapSeconds: nil,
            level: .excellent
        )
        return session
    }

    /// Course de référence ~13 km (IW-UI-01-C02) : reproduit le cas P0 des
    /// splits manquants — la distance système déclarée (12 500 m) est plus
    /// courte que la fin de la série effective (~13 200 m) ; sans le total
    /// effectif, les derniers kilomètres ne franchissaient aucun seuil.
    /// Porte aussi les séries de course complètes et le dénivelé HealthKit.
    private static func make_long_run_session(id: UUID, startOffset: TimeInterval) -> RunningSession {
        let duration: TimeInterval = 4320 // 72 min → ~5:15/km sur 13,2 km
        let start = Date().addingTimeInterval(startOffset)
        let end = start.addingTimeInterval(duration)
        let points = loop_points(start: start, durationSeconds: duration, aLat: 0.0189, bLon: 0.0278, wobble: 0.0008)
        let cumulative = cumulative_distances(points)
        let seriesTotalMeters = cumulative[cumulative.count - 1]

        // Dérive de FC volontaire (lente montée sur la seconde moitié).
        let heartRate = sample_series(start: start, end: end, period: 5) { i in
            150.0 + 8.0 * sin(Double(i) / 25.0) + 3.0 * sin(Double(i) / 9.0) + 9.0 * Double(i) / 864.0
        }
        let speed = sample_series(start: start, end: end, period: 5) { i in
            3.05 + 0.30 * sin(Double(i) / 16.0)
        }
        let power = sample_series(start: start, end: end, period: 5) { i in
            235.0 + 28.0 * sin(Double(i) / 16.0) + 4.0 * sin(Double(i) / 6.0)
        }
        let cadence = sample_series(start: start, end: end, period: 5) { i in
            168.0 + 4.0 * sin(Double(i) / 20.0)
        }
        let pace = sample_series(start: start, end: end, period: 5) { i in
            1000.0 / (3.05 + 0.30 * sin(Double(i) / 16.0))
        }
        let distance = heartRate.map { sample in
            MetricSample(timestamp: sample.timestamp, value: distance_at(sample.timestamp, start: start, cumulative: cumulative))
        }
        // Pas cumulés (compteur d'intervalle intégré) : ~1,05 m par pas.
        let stepTotal = seriesTotalMeters / 1.05
        let steps = sample_series(start: start, end: end, period: 60) { i in
            stepTotal * Double(i + 1) / Double(Int(duration / 60))
        }
        let strides = sample_series(start: start, end: end, period: 10) { i in
            1.05 + 0.02 * sin(Double(i) / 14.0)
        }
        let groundContact = sample_series(start: start, end: end, period: 10) { i in
            232.0 + 6.0 * sin(Double(i) / 14.0)
        }
        let oscillation = sample_series(start: start, end: end, period: 10) { i in
            7.2 + 0.4 * sin(Double(i) / 14.0)
        }

        let values = heartRate.map { $0.value }
        var session = RunningSession(id: id, startDate: start, endDate: end, sourceDevice: "watch")
        session.totalDuration = duration
        session.activeDuration = duration
        // P0 : distance système inférieure à la fin de la série effective.
        session.distanceMeters = min(12_500, seriesTotalMeters)
        session.gpsPoints = points
        session.rejectedPointCount = 6
        session.heartRateSamples = heartRate
        session.powerSamples = power
        session.cadenceSamples = cadence
        session.paceSamples = pace
        session.avgHeartRate = values.reduce(0, +) / Double(values.count)
        session.maxHeartRate = values.max()
        session.minHeartRate = values.min()
        let powerValues = power.map { $0.value }
        session.avgPower = powerValues.reduce(0, +) / Double(powerValues.count)
        session.maxPower = powerValues.max()
        session.avgCadence = 168
        session.maxCadence = 172
        session.minCadence = 164
        session.activeEnergyKcal = seriesTotalMeters / 1000.0 * 60.0
        if let total = session.activeEnergyKcal, duration > 0 {
            let count = max(1, Int(duration / 10))
            let weights = (0..<count).map { index in
                1.0 + 0.12 * sin(Double(index) * 0.39) + 0.06 * cos(Double(index) * 0.87)
            }
            let weightSum = weights.reduce(0, +)
            session.activeEnergyIntervals = (0..<count).map { index in
                let a = start.addingTimeInterval(duration * Double(index) / Double(count))
                let b = start.addingTimeInterval(duration * Double(index + 1) / Double(count))
                return EnergyInterval(start: a, end: b, kilocalories: total * weights[index] / weightSum)
            }
        }
        session.zoneSeconds = zone_seconds(from: heartRate)
        session.heartRateZones = HeartRateZones(zones: zones)
        // Météo portée par les métadonnées de la source (pas d'observation locale).
        let weatherTime = start.addingTimeInterval(duration / 2)
        session.weather = [WeatherSnapshot(
            observedAt: weatherTime,
            fetchedAt: weatherTime.addingTimeInterval(30),
            latitude: centerLat,
            longitude: centerLon,
            temperatureCelsius: 14.0,
            apparentTemperatureCelsius: 12.0,
            humidity: 0.65,
            windSpeedMs: 3.5,
            windGustMs: 6.0,
            windFromDegrees: 220.0,
            conditionCode: "partlycloudy",
            symbolName: "cloud.sun.fill",
            uvIndex: 2.0,
            pressureHpa: 1021.0,
            precipitationIntensityMmH: nil,
            source: .healthKitMetadata
        )]
        session.name = "Course 13 km (référence C02)"
        session.intent = .endurance
        session.appVersion = "1.0.0"
        session.dataSource = "watch"
        session.distanceSamples = distance
        // Séries de course réellement fournies (type par type).
        session.runningSpeedSamples = speed
        session.stepCountSamples = steps
        session.strideLengthSamples = strides
        session.groundContactTimeMsSamples = groundContact
        session.verticalOscillationCmSamples = oscillation
        session.totalSteps = stepTotal
        session.avgStepLengthMeters = 1.05
        // Dénivelé déclaré par la source (métadonnées HealthKit).
        session.hkElevationAscendedMeters = 180
        session.hkElevationDescendedMeters = 175
        session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: 51.2, sampleDate: end, source: "healthkit")
        return session
    }

    /// Séance partielle : GPS + allure seulement (montre éteinte en fin de
    /// course), interrompue et récupérée, coupure GPS au milieu du tracé.
    private static func make_partial_session(id: UUID, startOffset: TimeInterval, name: String) -> RunningSession {
        let duration: TimeInterval = 1140
        let start = Date().addingTimeInterval(startOffset)
        let end = start.addingTimeInterval(duration)
        let raw = straight_points(start: start, durationSeconds: duration, bend: 1.3)
        let mid = raw.count / 2
        let gapStart = raw[mid].timestamp
        let gapEnd = raw[min(mid + 30, raw.count - 1)].timestamp
        let points = Array(raw[0..<mid]) + Array(raw[min(mid + 30, raw.count)...])
        let cumulative = cumulative_distances(points)
        let totalMeters = cumulative[cumulative.count - 1]

        // Allure en s/km = 1000 m / vitesse (m/s) ; la vitesse oscille autour de 2,9 m/s (~10,4 km/h).
        let pace = sample_series(start: start, end: end, period: 5) { i in
            1000.0 / (2.9 + 0.25 * sin(Double(i) / 12.0))
        }
        let distance = pace.map { sample in
            MetricSample(timestamp: sample.timestamp, value: distance_at(sample.timestamp, start: start, cumulative: cumulative))
        }

        var session = RunningSession(id: id, startDate: start, endDate: end, sourceDevice: "watch")
        session.totalDuration = duration
        session.activeDuration = duration - 60
        session.pauses = [PauseInterval(start: start.addingTimeInterval(540), end: start.addingTimeInterval(600))]
        session.distanceMeters = totalMeters
        session.gpsPoints = points
        session.rejectedPointCount = 9
        session.gpsGaps = [gapEnd.timeIntervalSince(gapStart)]
        session.paceSamples = pace
        session.heartRateZones = HeartRateZones(zones: zones)
        session.isInterrupted = true
        session.name = name
        session.intent = .free
        session.appVersion = "1.0.0"
        session.dataSource = "watch"
        session.distanceSamples = distance
        session.gpsQuality = GPSQualityReport(
            validPointCount: points.count,
            rejectedPointCount: 9,
            meanAccuracy: 8.0,
            medianAccuracy: 7.5,
            worstAccuracy: 25.0,
            interruptionCount: 1,
            longestGapSeconds: gapEnd.timeIntervalSince(gapStart),
            level: .fair
        )
        return session
    }

    /// Activité Santé de vérification : course enregistrée par une autre source
    /// (Apple Watch) pour capturer la liste des activités et le détail importé.
    /// Plus ancienne que la séance partielle (-26 h) pour ne pas décaler l'ordre
    /// des cartes de test existantes ; elle apparaît en troisième position.
    public static func make_health_workout(now: Date = Date()) -> HealthWorkout {
        let duration: TimeInterval = 2400
        let start = now.addingTimeInterval(-30 * 3600)
        let end = start.addingTimeInterval(duration)
        let points = loop_points(start: start, durationSeconds: duration, aLat: 0.011, bLon: 0.016, wobble: 0.0004)
        let cumulative = cumulative_distances(points)
        let totalMeters = cumulative[cumulative.count - 1]

        // Effort un peu plus soutenu que les séances iWorkout (FC ~158 bpm).
        let heartRate = sample_series(start: start, end: end, period: 5) { i in
            158.0 + 9.0 * sin(Double(i) / 20.0) + 5.0 * sin(Double(i) / 6.0) + 4.0 * Double(i) / 480.0
        }
        let values = heartRate.map { $0.value }
        let meanHR = values.reduce(0, +) / Double(values.count)

        // Allure globale cohérente avec la distance GPS et la durée (s/km).
        let avgPace = totalMeters > 0 ? duration * 1000.0 / totalMeters : 0.0

        return HealthWorkout(
            id: "CCCC0002-0000-0000-0000-000000000001",
            startDate: start,
            duration: duration,
            activityTypeName: "Course en extérieur",
            sourceName: "Apple Watch",
            distanceMeters: totalMeters,
            avgPaceSecPerKm: avgPace,
            minHeartRate: values.min(),
            avgHeartRate: meanHR,
            maxHeartRate: values.max(),
            activeEnergyKcal: totalMeters / 1000.0 * 64.0,
            routePoints: points,
            heartRateSamples: heartRate,
            vo2maxMlPerKgMin: 45.2,
            gpsMeanAccuracyMeters: 7.5,
            gpsWorstAccuracyMeters: 18.0
        )
    }
}
#endif
