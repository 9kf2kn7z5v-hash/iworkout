#if DEBUG
import Foundation

/// Historique d'entraînement SIMULÉ (builds Debug, mode vérification uniquement).
///
/// Il sert à vérifier les records, les projections, la charge et les observations
/// sur un cas connu : un profil virtuel dont l'allure au seuil est fixée semaine
/// par semaine, avec un semi-marathon en 1 h 39 il y a environ onze mois, une coupure,
/// puis une reprise. Les tests comparent les calculs de l'app à ces valeurs connues.
/// Aucune de ces données n'existe dans l'app livrée.
public enum DemoTrainingHistory {

    public enum Kind: String, Sendable, CaseIterable {
        case easy, long, tempo, intervals, race
    }

    public struct Plan: Sendable {
        public let kind: Kind
        /// Jours avant aujourd'hui.
        public let daysAgo: Int
        public let meters: Double
        public let route: Int
    }

    public static let maxHeartRate = 190.0
    public static let restingHeartRate = 52.0
    /// Durée du semi-marathon de référence (1 h 39 min 12 s).
    public static let halfMarathonSeconds = 5_952.0
    public static let halfMarathonDaysAgo = 336

    /// Vitesse au seuil (m/s) du modèle, `weeks` semaines avant aujourd'hui.
    public static func thresholdSpeed(weeksAgo weeks: Double) -> Double {
        let nodes: [(Double, Double)] = [(64, 3.52), (48, 3.76), (44, 3.72), (34, 3.42), (28, 3.32), (16, 3.44), (6, 3.54), (0, 3.60)]
        guard let first = nodes.first, let last = nodes.last else { return 3.5 }
        if weeks >= first.0 { return first.1 }
        if weeks <= last.0 { return last.1 }
        for index in 1..<nodes.count where weeks >= nodes[index].0 {
            let a = nodes[index - 1], b = nodes[index]
            let share = (a.0 - weeks) / (a.0 - b.0)
            return a.1 + (b.1 - a.1) * share
        }
        return last.1
    }

    /// Calendrier déterministe des séances.
    public static func plans() -> [Plan] {
        var random = Generator(seed: 42)
        var result: [Plan] = []
        for week in stride(from: 62, through: 0, by: -1) {
            // Coupure de trois semaines après l'automne précédent.
            if (31...33).contains(week) { continue }
            let light = week % 4 == 0
            let volume = week > 34 ? 1.0 : week > 20 ? 0.72 : 0.9
            func day(_ offset: Int) -> Int { week * 7 + offset }
            if week * 7 != halfMarathonDaysAgo {
                result.append(Plan(kind: .long, daysAgo: day(0), meters: (light ? 12_500 : 15_500 + random.unit() * 3_500) * volume, route: 1))
            } else {
                result.append(Plan(kind: .race, daysAgo: halfMarathonDaysAgo, meters: 21_097.5, route: 4))
            }
            result.append(Plan(kind: .easy, daysAgo: day(2), meters: (6_500 + random.unit() * 2_500) * volume, route: week % 2 == 0 ? 0 : 2))
            if !light {
                result.append(Plan(kind: week % 2 == 0 ? .intervals : .tempo, daysAgo: day(4), meters: 9_500 * volume, route: week % 2 == 0 ? 3 : 0))
            }
            if week > 34 || week < 14 {
                result.append(Plan(kind: .easy, daysAgo: day(5), meters: 5_200, route: 0))
            }
        }
        // Un 10 km récent couru à fond : référence de forme actuelle.
        result.append(Plan(kind: .race, daysAgo: 17, meters: 10_000, route: 1))
        return result.filter { $0.daysAgo > 0 }.sorted { $0.daysAgo > $1.daysAgo }
    }

    /// Séances complètes (GPS toutes les `step` secondes).
    public static func sessions(now: Date = Date(), step: Double = 5) -> [RunningSession] {
        plans().enumerated().map { make($0.element, index: $0.offset, now: now, step: step) }
    }

    // MARK: - Physique et physiologie du modèle

    private static func make(_ plan: Plan, index: Int, now: Date, step: Double) -> RunningSession {
        var random = Generator(seed: UInt64(1_000 + index))
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -plan.daysAgo, to: calendar.startOfDay(for: now)) ?? now
        let start = day.addingTimeInterval((plan.kind == .race ? 9.5 : 18.0) * 3_600 + (random.unit() - 0.5) * 2_400)
        let threshold = thresholdSpeed(weeksAgo: Double(plan.daysAgo) / 7)
        let schedule = segments(plan, threshold: threshold)
        let route = Route.all[plan.route]
        let month = calendar.component(.month, from: start)
        let temperature = 12 - 9 * cos(Double(month - 1) / 12 * 2 * .pi) + (random.unit() - 0.5) * 6

        var points: [GPSSample] = [], heart: [MetricSample] = [], distance: [MetricSample] = []
        var power: [MetricSample] = [], cadence: [MetricSample] = [], stride: [MetricSample] = []
        var contact: [MetricSample] = [], oscillation: [MetricSample] = [], speeds: [MetricSample] = []
        var steps: [MetricSample] = [], pace: [MetricSample] = []
        var covered = 0.0, seconds = 0.0, stepCount = 0.0, beat = restingHeartRate + 22, speed = 0.0, noise = 0.0
        var segment = 0, segmentCovered = 0.0
        distance.append(MetricSample(timestamp: start, value: 0))
        while covered < plan.meters - 0.01, segment < schedule.count, seconds < 6 * 3_600 {
            let place = route.position(at: covered)
            let ahead = route.position(at: covered + 12)
            let grade = max(-0.12, min(0.12, (ahead.altitude - place.altitude) / 12))
            noise = noise * 0.92 + (random.unit() - 0.5) * 0.05
            // Coût énergétique (Minetti) : la vitesse baisse en montée, à effort égal.
            let cost = 1 + 3.2 * grade + 12 * grade * grade
            let steady = plan.kind == .race
            let target = schedule[segment].speed * (steady ? 1 : 1 + noise) / max(0.7, cost)
            speed += (target - speed) * min(1, step / 6)
            let remaining = min(plan.meters - covered, schedule[segment].meters - segmentCovered)
            var elapsed = step
            var advance = speed * step
            if advance >= remaining { elapsed = max(0.2, remaining / max(0.5, speed)); advance = remaining }
            covered += advance; segmentCovered += advance; seconds += elapsed
            if segmentCovered >= schedule[segment].meters - 0.01 { segment += 1; segmentCovered = 0 }
            let time = start.addingTimeInterval(seconds)
            let effort = speed * cost / threshold
            let drift = max(0, seconds / 60 - 25) * 0.055 + max(0, temperature - 16) * 0.3
            let reserve = max(0.25, min(0.99, 0.89 + (effort - 1) * 0.98))
            let goal = min(maxHeartRate - 1, restingHeartRate + (maxHeartRate - restingHeartRate) * reserve + drift)
            beat += (goal - beat) * min(1, elapsed / 38)
            let rhythm = 160 + 9 * (speed - 2.6) + (random.unit() - 0.5) * 2
            stepCount += rhythm / 60 * elapsed
            let position = route.position(at: covered)
            points.append(GPSSample(timestamp: time, latitude: position.latitude + (random.unit() - 0.5) * 0.000012,
                                    longitude: position.longitude + (random.unit() - 0.5) * 0.000016,
                                    altitude: position.altitude + (random.unit() - 0.5) * 0.4, horizontalAccuracy: 4 + random.unit() * 3, speedMs: speed))
            distance.append(MetricSample(timestamp: time, value: covered))
            heart.append(MetricSample(timestamp: time, value: (beat + (random.unit() - 0.5) * 1.6).rounded()))
            speeds.append(MetricSample(timestamp: time, value: speed))
            pace.append(MetricSample(timestamp: time, value: 1_000 / max(0.5, speed)))
            power.append(MetricSample(timestamp: time, value: 70 * 1.04 * speed * cost + (random.unit() - 0.5) * 8))
            cadence.append(MetricSample(timestamp: time, value: rhythm))
            steps.append(MetricSample(timestamp: time, value: stepCount))
            let fatigue = max(0, seconds / 60 - 50) * 0.12
            stride.append(MetricSample(timestamp: time, value: speed / rhythm * 60))
            contact.append(MetricSample(timestamp: time, value: 268 - 28 * (speed - 2.6) + fatigue + (random.unit() - 0.5) * 4))
            oscillation.append(MetricSample(timestamp: time, value: 8.6 + 0.35 * (speed - 2.6) + (random.unit() - 0.5) * 0.3))
        }
        // La durée du semi de référence est exacte : c'est la valeur que l'app doit retrouver.
        if plan.kind == .race && plan.meters > 20_000 {
            let scale = halfMarathonSeconds / seconds
            func rescale(_ samples: [MetricSample]) -> [MetricSample] {
                samples.map { MetricSample(timestamp: start.addingTimeInterval($0.timestamp.timeIntervalSince(start) * scale), value: $0.value) }
            }
            heart = rescale(heart); distance = rescale(distance); power = rescale(power); cadence = rescale(cadence)
            stride = rescale(stride); contact = rescale(contact); oscillation = rescale(oscillation); steps = rescale(steps)
            speeds = rescale(speeds).map { MetricSample(timestamp: $0.timestamp, value: $0.value / scale) }
            pace = rescale(pace).map { MetricSample(timestamp: $0.timestamp, value: $0.value * scale) }
            points = points.map { point in
                GPSSample(timestamp: start.addingTimeInterval(point.timestamp.timeIntervalSince(start) * scale), latitude: point.latitude,
                          longitude: point.longitude, altitude: point.altitude, horizontalAccuracy: point.horizontalAccuracy, speedMs: point.speedMs / scale)
            }
            seconds = halfMarathonSeconds
        }

        var session = RunningSession(id: identifier(index), startDate: start, endDate: start.addingTimeInterval(seconds), sourceDevice: "watch")
        session.totalDuration = seconds
        session.activeDuration = seconds
        session.distanceMeters = plan.meters
        session.gpsPoints = points
        session.heartRateSamples = heart
        session.powerSamples = power
        session.cadenceSamples = cadence
        session.paceSamples = pace
        session.runningSpeedSamples = speeds
        session.distanceSamples = distance
        session.stepCountSamples = steps
        session.strideLengthSamples = stride
        session.groundContactTimeMsSamples = contact
        session.verticalOscillationCmSamples = oscillation
        func average(_ samples: [MetricSample]) -> Double? { samples.isEmpty ? nil : samples.map(\.value).reduce(0, +) / Double(samples.count) }
        session.avgHeartRate = average(heart); session.maxHeartRate = heart.map(\.value).max(); session.minHeartRate = heart.map(\.value).min()
        session.startHeartRate = heart.first?.value; session.endHeartRate = heart.last?.value
        session.avgPower = average(power); session.maxPower = power.map(\.value).max()
        session.avgCadence = average(cadence); session.maxCadence = cadence.map(\.value).max(); session.minCadence = cadence.map(\.value).min()
        session.totalSteps = stepCount
        session.avgStepLengthMeters = average(stride)
        session.activeEnergyKcal = plan.meters / 1_000 * 70 * 0.98
        session.totalEnergyKcal = plan.meters / 1_000 * 70 * 0.98 + seconds / 60 * 1.2
        session.heartRateZones = HeartRateZones(zones: zones)
        session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(heart_rate_samples: heart, zones: session.heartRateZones,
                                                                      end: session.endDate, start: start, pauses: [])
        session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: 3.5 + 12 * threshold * 1.075, sampleDate: session.endDate, source: "healthkit")
        session.weather = [WeatherSnapshot(observedAt: start, fetchedAt: start, latitude: route.origin.0, longitude: route.origin.1,
                                           temperatureCelsius: temperature, apparentTemperatureCelsius: temperature - 1, humidity: 0.6,
                                           windSpeedMs: 2 + random.unit() * 3, windGustMs: 6, windFromDegrees: random.unit() * 360,
                                           conditionCode: "partlycloudy", symbolName: "cloud.sun.fill", uvIndex: 1, pressureHpa: 1_016,
                                           precipitationIntensityMmH: 0)]
        session.name = title(plan)
        session.intent = plan.kind == .race ? .race : plan.kind == .intervals ? .intervals : plan.kind == .tempo ? .threshold : .endurance
        session.appVersion = "1.0.0"
        session.dataSource = "watch"
        session.gpsQuality = GPSQualityReport(validPointCount: points.count, rejectedPointCount: 0, meanAccuracy: 5.5, medianAccuracy: 5.4,
                                              worstAccuracy: 7, interruptionCount: 0, longestGapSeconds: nil, level: .excellent)
        return session
    }

    public static let zones: [HeartRateZone] = [
        HeartRateZone(index: 1, name: "Récupération", upperBoundBpm: 134),
        HeartRateZone(index: 2, name: "Endurance", upperBoundBpm: 148),
        HeartRateZone(index: 3, name: "Aérobie", upperBoundBpm: 161),
        HeartRateZone(index: 4, name: "Seuil", upperBoundBpm: 175),
        HeartRateZone(index: 5, name: "Maximal", upperBoundBpm: 220)
    ]

    private static func title(_ plan: Plan) -> String {
        switch plan.kind {
        case .easy: return "Footing"
        case .long: return "Sortie longue"
        case .tempo: return "Séance au seuil"
        case .intervals: return "6 × 800 m sur piste"
        case .race: return plan.meters > 20_000 ? "Semi-marathon" : "Course 10 km"
        }
    }

    private static func segments(_ plan: Plan, threshold: Double) -> [(meters: Double, speed: Double)] {
        switch plan.kind {
        case .easy: return [(plan.meters, threshold * 0.79)]
        case .long: return [(plan.meters, threshold * 0.80)]
        case .race: return [(plan.meters, plan.meters > 20_000 ? threshold * 0.965 : threshold * 1.005)]
        case .tempo:
            let work = min(5_200, plan.meters * 0.55)
            return [((plan.meters - work) * 0.6, threshold * 0.78), (work, threshold * 0.99), ((plan.meters - work) * 0.4, threshold * 0.74)]
        case .intervals:
            var parts: [(meters: Double, speed: Double)] = [(2_000, threshold * 0.77)]
            for _ in 0..<6 { parts += [(800, threshold * 1.08), (200, threshold * 0.6)] }
            parts.append((max(400, plan.meters - 8_000), threshold * 0.74))
            return parts
        }
    }

    private static func identifier(_ index: Int) -> UUID {
        UUID(uuidString: "DDDD0001-0000-0000-0000-" + String(format: "%012d", index)) ?? UUID()
    }

    // MARK: - Parcours de test

    struct Route: Sendable {
        let origin: (Double, Double)
        let radiusNorth: Double
        let radiusEast: Double
        let hills: Double
        let lobes: Double

        /// Cinq parcours fermés : parc 5,2 km, grande boucle 10,4 km, quais 8 km, piste 400 m, semi 21,1 km.
        static let all: [Route] = [
            Route(origin: (48.8283, 2.4330), perimeter: 5_200, ratio: 0.7, hills: 9, lobes: 3),
            Route(origin: (48.8283, 2.4330), perimeter: 10_400, ratio: 0.8, hills: 16, lobes: 4),
            Route(origin: (48.8462, 2.3660), perimeter: 8_000, ratio: 0.35, hills: 4, lobes: 2),
            Route(origin: (48.8238, 2.4075), perimeter: 400, ratio: 0.55, hills: 0, lobes: 0),
            Route(origin: (48.8630, 2.3110), perimeter: 21_097.5, ratio: 0.6, hills: 12, lobes: 5)
        ]

        init(origin: (Double, Double), perimeter: Double, ratio: Double, hills: Double, lobes: Double) {
            self.origin = origin
            // Périmètre d'une ellipse (Ramanujan) : rayon est tel que la boucle ait la longueur voulue.
            let h = pow((1 - ratio) / (1 + ratio), 2)
            let factor = Double.pi * (1 + ratio) * (1 + 3 * h / (10 + sqrt(4 - 3 * h)))
            radiusEast = perimeter / factor
            radiusNorth = radiusEast * ratio
            self.hills = hills
            self.lobes = lobes
            self.perimeter = perimeter
        }
        let perimeter: Double

        func position(at meters: Double) -> (latitude: Double, longitude: Double, altitude: Double) {
            // Paramétrage à vitesse constante approché : correction du premier ordre de l'abscisse curviligne.
            let base = meters / perimeter * 2 * .pi
            let ratio = radiusNorth / radiusEast
            let k = (1 - ratio * ratio) / (1 + ratio * ratio) / 4
            let angle = base - k * sin(2 * base)
            let north = radiusNorth * sin(angle), east = radiusEast * (cos(angle) - 1)
            let altitude = 45 + hills * (0.6 * sin(angle * 2) + 0.4 * sin(angle * lobes + 1))
            return (origin.0 + north / 111_320, origin.1 + east / (111_320 * cos(origin.0 * .pi / 180)), altitude)
        }
    }

    /// Générateur déterministe (SplitMix64) : le même historique à chaque lancement.
    struct Generator {
        private var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }
}
#endif
