import Foundation

/// Empreinte compacte d'une séance : tout ce dont ont besoin les records, la charge,
/// les tendances, les observations et la recherche de parcours, sans les séries brutes.
///
/// Elle est calculée une seule fois par séance, hors de l'interface, puis conservée
/// dans un cache recalculable. Les réglages cardiaques n'y figurent pas : l'histogramme
/// par battement permet de recalculer charge et zones quand ils changent.
public struct SessionDigest: Identifiable, Hashable, Codable, Sendable {
    /// À incrémenter dès qu'un calcul change : les empreintes antérieures sont refaites.
    public static let formulaVersion = 5

    /// Durées des courbes « meilleure moyenne tenue », en secondes.
    public static let curveDurations: [Int] = [30, 60, 120, 180, 300, 420, 600, 720, 1_200, 1_800, 2_700, 3_600, 5_400, 7_200]

    /// Temps et mètres (corrigés de la pente si l'altitude existe) à un palier cardiaque de 5 bpm.
    public struct PulseBand: Hashable, Codable, Sendable {
        public let bpm: Int
        public var seconds: Double
        public var meters: Double
        public init(bpm: Int, seconds: Double, meters: Double) {
            self.bpm = bpm
            self.seconds = seconds
            self.meters = meters
        }
    }

    /// Moyenne du premier et du dernier tiers actif : évolution technique avec la fatigue.
    public struct Fade: Hashable, Codable, Sendable {
        public let first: Double
        public let last: Double
        public var percent: Double { first > 0 ? 100 * (last - first) / first : 0 }
        public init(first: Double, last: Double) {
            self.first = first
            self.last = last
        }
    }

    public let id: UUID
    public let start: Date
    public let end: Date
    public let activeSeconds: Double
    public let meters: Double
    public let activity: String
    public let setting: RunningEffort.Setting
    public var intent: SessionIntent?

    public var heartSeconds: [Int: Double] = [:]
    public var meanHeart: Double?
    public var maxHeart: Double?
    public var pulseBands: [PulseBand] = []
    /// Découplage vitesse/FC en %, séances continues de 20 minutes au moins.
    public var decoupling: Double?
    public var powerDecoupling: Double?
    /// Temps actif à partir duquel l'efficacité (mètres plats par battement) reste plus de 5 % sous
    /// celle de la première demi-heure. Nil si cela n'arrive pas.
    public var driftOnset: Double?
    /// Temps actif jusqu'où cette dérive a pu être recherchée. Nil si la séance est trop courte.
    public var driftCovered: Double?

    public var ascent: Double?
    public var descent: Double?
    /// Distance plate de même effort. Nil sans altitude exploitable.
    public var equivalentMeters: Double?
    public var climbs: [Climb] = []

    public var power: Double?
    public var cadence: Double?
    public var stride: Double?
    public var contact: Double?
    public var oscillation: Double?
    public var fades: [String: Fade] = [:]

    /// Mètres maximaux parcourus et puissance moyenne maximale sur chaque durée continue.
    public var distanceCurve: [Int: Double] = [:]
    public var powerCurve: [Int: Double] = [:]
    public var paceVariability: Double?
    public var firstHalfSeconds: Double?
    public var secondHalfSeconds: Double?
    public var efforts: [RunningEffort] = []
    public var repetitions: [Repetition] = []
    /// Vitesses réelles (m/s) des trois tiers du temps actif.
    public var thirdSpeeds: [Double] = []

    /// Parcours simplifié, pour les comparaisons et la carte d'ensemble.
    public var track: RouteShape?
    public var temperature: Double?
    public var humidity: Double?
    public var vo2max: Double?
    /// Écoutes de la séance, nil si aucune.
    public var media: [MediaListen]?

    public init(id: UUID, start: Date, end: Date, activeSeconds: Double, meters: Double, activity: String,
                setting: RunningEffort.Setting = .unknown, intent: SessionIntent? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.activeSeconds = activeSeconds
        self.meters = meters
        self.activity = activity
        self.setting = setting
        self.intent = intent
    }

    // MARK: - Valeurs dérivées

    public var isRun: Bool { Self.is_run(activity) }

    /// Vrai pour une course, quel que soit le lieu : « Course à pied », « Course sur tapis »…
    public static func is_run(_ activity: String) -> Bool {
        activity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("course")
    }
    public var pace: Double? { RunningMath.pace_sec_per_km(active_seconds: activeSeconds, distance_meters: meters) }
    public var adjustedPace: Double? {
        equivalentMeters.flatMap { RunningMath.pace_sec_per_km(active_seconds: activeSeconds, distance_meters: $0) }
    }
    public var heartCoverage: Double {
        activeSeconds > 0 ? min(1, heartSeconds.values.reduce(0, +) / activeSeconds) : 0
    }
    public var hasReliableHeart: Bool { heartCoverage >= 0.8 }
    /// Facteur d'efficacité : mètres plats par minute et par battement.
    public var efficiency: Double? {
        guard let meanHeart, meanHeart > 0, activeSeconds > 0, hasReliableHeart else { return nil }
        return (equivalentMeters ?? meters) * 60 / activeSeconds / meanHeart
    }

    /// TRIMP de Banister recalculé depuis l'histogramme, avec les réglages courants.
    /// Nil si la fréquence cardiaque couvre moins de 80 % du temps actif.
    public func trimp(_ settings: AppSettings) -> Double? {
        let rest = Double(settings.restingHeartRateBpm), range = Double(settings.maxHeartRateBpm) - rest
        guard hasReliableHeart, range >= TrimpCalculator.minHrRangeBpm else { return nil }
        return heartSeconds.reduce(0) { total, item in
            total + TrimpCalculator.banister_contribution(minutes: item.value / 60, hrr: max(0, (Double(item.key) - rest) / range),
                                                          gender: settings.trimpGender)
        }
    }

    public func zoneSeconds(_ zones: HeartRateZones) -> [Int: Double] {
        heartSeconds.reduce(into: [:]) { $0[zones.zone_index(for_bpm: Double($1.key)), default: 0] += $1.value }
    }

    /// Vitesse équivalente à plat (m/s) à une fréquence cardiaque donnée, interpolée
    /// entre les paliers mesurés. Nil hors de la plage réellement observée.
    public func speed(atHeart bpm: Double) -> Double? { Self.speed(atHeart: bpm, bands: pulseBands) }

    public static func speed(atHeart bpm: Double, bands: [PulseBand], minimumSeconds: Double = 180) -> Double? {
        let usable = bands.filter { $0.seconds >= minimumSeconds && $0.meters > 0 }.sorted { $0.bpm < $1.bpm }
        guard let first = usable.first, let last = usable.last else { return nil }
        let centers = usable.map { Double($0.bpm) + 2.5 }
        let speeds = usable.map { $0.meters / $0.seconds }
        if usable.count == 1 { return abs(centers[0] - bpm) <= 2.5 ? speeds[0] : nil }
        guard bpm >= Double(first.bpm), bpm <= Double(last.bpm) + 5 else { return nil }
        let clamped = min(centers[centers.count - 1], max(centers[0], bpm))
        for index in 1..<centers.count where clamped <= centers[index] {
            // Deux paliers trop éloignés ne permettent pas d'interpoler.
            guard centers[index] - centers[index - 1] <= 10 else {
                return min(abs(clamped - centers[index]), abs(clamped - centers[index - 1])) <= 2.5
                    ? speeds[abs(clamped - centers[index]) < abs(clamped - centers[index - 1]) ? index : index - 1] : nil
            }
            let fraction = (clamped - centers[index - 1]) / (centers[index] - centers[index - 1])
            return speeds[index - 1] + fraction * (speeds[index] - speeds[index - 1])
        }
        return speeds.last
    }
}

/// Contexte physiologique d'un meilleur effort, mesuré sur le segment lui-même.
public struct EffortContext: Hashable, Codable, Sendable {
    public let meanHeart: Double?
    public let maxHeart: Double?
    public let ascent: Double?
    public let descent: Double?
    /// Distance plate de même effort. Nil sans altitude exploitable sur le segment.
    public let equivalentMeters: Double?

    public init(meanHeart: Double?, maxHeart: Double?, ascent: Double?, descent: Double?, equivalentMeters: Double? = nil) {
        self.meanHeart = meanHeart
        self.maxHeart = maxHeart
        self.ascent = ascent
        self.descent = descent
        self.equivalentMeters = equivalentMeters
    }
}

extension SessionDigest {
    /// Échauffement exclu des comparaisons allure/FC : la fréquence cardiaque n'est pas stabilisée.
    static let warmupSeconds = 480.0
    /// Fenêtre d'appariement allure/FC.
    static let pulseWindow = 60.0

    public static func make(_ session: RunningSession, indoor: Bool? = nil, weather: [WeatherSnapshot] = []) -> SessionDigest {
        let resolved = DistanceSeriesResolver.resolve(session).samples
        let distance = resolved.filter { $0.timestamp >= session.startDate && $0.timestamp <= session.endDate }
        var efforts = RunningEffort.analyze(session, indoor: indoor)
        var digest = SessionDigest(id: session.id, start: session.startDate, end: session.endDate,
                                   activeSeconds: session.activeDuration.isFinite ? max(0, session.activeDuration) : 0,
                                   meters: session.distanceMeters.isFinite ? max(0, session.distanceMeters) : 0,
                                   activity: session.activityTypeName,
                                   setting: RunningEffort.setting(of: session, indoor: indoor), intent: session.intent)
        if Task.isCancelled { return digest }

        // Fréquence cardiaque : mêmes bornes physiologiques et mêmes trous tolérés que le TRIMP.
        let heart = CoveredIntegral(session.heartRateSamples, start: session.startDate, end: session.endDate,
                                    pauses: session.pauses, maxGap: TrimpCalculator.maxIntervalSeconds,
                                    valid: TrimpCalculator.minPhysiologicalBpm...TrimpCalculator.maxPhysiologicalBpm)
        digest.heartSeconds = heart.histogram
        digest.meanHeart = heart.mean(session.startDate, session.endDate)?.value ?? session.avgHeartRate
        digest.maxHeart = heart.maximum(session.startDate, session.endDate) ?? session.maxHeartRate

        // Terrain.
        let slices = GradeAdjustment.slices(session)
        digest.equivalentMeters = GradeAdjustment.equivalent_meters(digest.meters, slices: slices)
        digest.climbs = ClimbDetector.climbs(slices)
        let elevation = ElevationAnalyzer.gps_segments(TrackSeries.normalized_points(session.gpsPoints))
        let gps = ElevationAnalyzer.totals(elevation, from: session.startDate, to: session.endDate)
        digest.ascent = session.hkElevationAscendedMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? gps?.gain
        digest.descent = session.hkElevationDescendedMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? gps?.loss

        // Les meilleurs efforts portent leur contexte : inutile de rouvrir la séance pour l'afficher.
        for index in efforts.indices {
            let effort = efforts[index]
            let pulse = heart.mean(effort.start, effort.end)
            let reliable = pulse.map { $0.seconds >= 0.7 * effort.seconds } ?? false
            let relief = ElevationAnalyzer.totals(elevation, from: effort.start, to: effort.end)
            let inside = slices.filter { $0.start < effort.end && $0.end > effort.start }
            efforts[index].context = EffortContext(meanHeart: reliable ? pulse?.value : nil,
                                                   maxHeart: reliable ? heart.maximum(effort.start, effort.end) : nil,
                                                   ascent: relief?.gain, descent: relief?.loss,
                                                   equivalentMeters: GradeAdjustment.equivalent_meters(effort.meters, slices: inside))
        }
        digest.efforts = efforts
        if Task.isCancelled { return digest }

        let windows = pulse_windows(session, distance: distance, slices: slices, heart: heart)
        for window in windows {
            let key = Int(window.bpm / 5) * 5
            if let index = digest.pulseBands.firstIndex(where: { $0.bpm == key }) {
                digest.pulseBands[index].seconds += pulseWindow
                digest.pulseBands[index].meters += window.meters
            } else {
                digest.pulseBands.append(PulseBand(bpm: key, seconds: pulseWindow, meters: window.meters))
            }
        }
        digest.pulseBands.sort { $0.bpm < $1.bpm }
        (digest.driftOnset, digest.driftCovered) = drift(windows)
        if let drift = HRDriftCalculator.compute(.init(startDate: session.startDate, endDate: session.endDate, pauses: session.pauses,
                                                       heartRateSamples: session.heartRateSamples.filter { (40...230).contains($0.value) },
                                                       distanceSamples: distance, powerSamples: session.powerSamples,
                                                       activeDuration: session.activeDuration)) {
            if let a = drift.firstHalfSpeedKmh, let b = drift.secondHalfSpeedKmh, a > 0, b > 0 {
                digest.decoupling = 100 * (1 - (b / drift.secondHalfHeartRateBpm) / (a / drift.firstHalfHeartRateBpm))
            }
            if drift.usedPower { digest.powerDecoupling = drift.decouplingPercent }
        }
        dynamics(session, into: &digest)
        curves(session, distance: distance, into: &digest)

        if let halves = RunningMath.distance_halves(session: session, samples: distance) {
            digest.firstHalfSeconds = halves.firstSeconds
            digest.secondHalfSeconds = halves.secondSeconds
        }
        let paces = kilometer_paces(session, distance: distance)
        if paces.count >= 3, let mean = RunningMath.mean(paces), mean > 0 {
            digest.paceVariability = 100 * SessionRecords.standard_deviation(paces) / mean
        }
        digest.repetitions = IntervalDetector.detect(distance: distance, start: session.startDate, end: session.endDate, pauses: session.pauses)
        digest.thirdSpeeds = third_speeds(session, distance: distance)

        let route = RouteShape(points: session.gpsPoints, activityTypeName: session.activityTypeName, limit: 400)
        if !route.isEmpty { digest.track = route }
        let observed = session.weather.isEmpty ? weather : session.weather
        digest.temperature = RunningMath.mean(observed.map(\.temperatureCelsius).filter(\.isFinite))
        digest.humidity = RunningMath.mean(observed.compactMap(\.humidity).filter(\.isFinite))
        digest.vo2max = session.vo2maxAtDate?.valueMlPerKgMin
        let listens = MediaPace.listens(session, distance: distance)
        if !listens.isEmpty { digest.media = listens }
        return digest
    }

    struct PulseMinute {
        /// Temps actif au début de la minute.
        let active: Double
        let bpm: Double
        let meters: Double
    }

    /// Recherche le début d'une dérive durable : moyenne glissante de dix minutes comparée à la
    /// période de 8 à 30 min. Le retour ultérieur sous le seuil annule la détection.
    static func drift(_ windows: [PulseMinute]) -> (onset: Double?, covered: Double?) {
        let reference = windows.filter { $0.active < 1_800 }
        guard reference.count >= 12, let last = windows.last, last.active >= 3_000 else { return (nil, nil) }
        func efficiency(_ items: ArraySlice<PulseMinute>) -> Double {
            items.reduce(0) { $0 + $1.meters } / max(1, items.reduce(0) { $0 + $1.bpm })
        }
        let normal = efficiency(reference[...])
        guard normal > 0 else { return (nil, nil) }
        var onset: Double?
        var index = reference.count
        while index + 10 <= windows.count {
            let window = windows[index..<(index + 10)]
            if efficiency(window) < 0.95 * normal { onset = onset ?? window.first?.active } else { onset = nil }
            index += 1
        }
        return (onset, last.active + pulseWindow)
    }

    /// Mètres plats courus et fréquence cardiaque, par fenêtres d'une minute après
    /// l'échauffement. Les minutes marchées, coupées ou mal mesurées sont écartées.
    private static func pulse_windows(_ session: RunningSession, distance: [MetricSample], slices: [GradeAdjustment.Slice],
                                      heart: CoveredIntegral) -> [PulseMinute] {
        guard distance.count >= 3, !heart.isEmpty else { return [] }
        var result: [PulseMinute] = []
        var cursor = 0, slice = 0, elapsed = 0.0
        func meters(at date: Date) -> Double? {
            while cursor + 1 < distance.count && distance[cursor + 1].timestamp <= date { cursor += 1 }
            guard cursor + 1 < distance.count, distance[cursor].timestamp <= date else { return nil }
            let a = distance[cursor], b = distance[cursor + 1]
            let gap = b.timestamp.timeIntervalSince(a.timestamp)
            guard gap > 0, gap <= 65 else { return nil }
            return a.value + (b.value - a.value) * date.timeIntervalSince(a.timestamp) / gap
        }
        for (from, to) in SplitCalculator.active_intervals(start: session.startDate, end: session.endDate, pauses: session.pauses) {
            defer { elapsed += to.timeIntervalSince(from) }
            var start = max(from, session.startDate.addingTimeInterval(warmupSeconds))
            while start.addingTimeInterval(pulseWindow) <= to {
                let finish = start.addingTimeInterval(pulseWindow)
                defer { start = finish }
                guard let a = meters(at: start), let b = meters(at: finish), b - a >= 90, b - a <= 480,
                      let pulse = heart.mean(start, finish), pulse.seconds >= 0.8 * pulseWindow else { continue }
                // Facteur de pente moyen des tronçons qui recouvrent la minute.
                while slice < slices.count && slices[slice].end <= start { slice += 1 }
                var index = slice, raw = 0.0, flat = 0.0
                while index < slices.count && slices[index].start < finish {
                    raw += slices[index].meters
                    flat += slices[index].equivalentMeters
                    index += 1
                }
                let factor = raw > 60 ? flat / raw : 1
                result.append(PulseMinute(active: elapsed + start.timeIntervalSince(from), bpm: pulse.value, meters: (b - a) * factor))
            }
        }
        return result
    }

    private static func dynamics(_ session: RunningSession, into digest: inout SessionDigest) {
        let active = SplitCalculator.active_intervals(start: session.startDate, end: session.endDate, pauses: session.pauses)
        let total = active.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) }
        func instant(_ fraction: Double) -> Date {
            var left = total * fraction
            for (from, to) in active {
                let length = to.timeIntervalSince(from)
                if left <= length { return from.addingTimeInterval(left) }
                left -= length
            }
            return session.endDate
        }
        let firstCut = instant(1.0 / 3), lastCut = instant(2.0 / 3)
        func summary(_ samples: [MetricSample], _ key: String, gap: Double = 30) -> Double? {
            guard !samples.isEmpty else { return nil }
            let integral = CoveredIntegral(samples, start: session.startDate, end: session.endDate, pauses: session.pauses,
                                           maxGap: gap, valid: 0.0001...1_000_000)
            guard let mean = integral.mean(session.startDate, session.endDate), mean.seconds >= 0.5 * total else { return nil }
            if total >= 1_200, let first = integral.mean(session.startDate, firstCut), let last = integral.mean(lastCut, session.endDate),
               first.seconds >= 0.25 * total / 3 * 2, last.seconds >= 0.25 * total / 3 * 2 {
                digest.fades[key] = Fade(first: first.value, last: last.value)
            }
            return mean.value
        }
        digest.power = summary(session.powerSamples, "power") ?? session.avgPower
        digest.cadence = summary(session.cadenceSamples, "cadence", gap: 90) ?? session.avgCadence
        digest.stride = summary(session.strideLengthSamples, "stride", gap: 60) ?? session.avgStepLengthMeters
        digest.contact = summary(session.groundContactTimeMsSamples, "contact", gap: 60)
        digest.oscillation = summary(session.verticalOscillationCmSamples, "oscillation", gap: 60)
    }

    /// Meilleures moyennes tenues sans pause ni trou de mesure de plus de 65 s.
    private static func curves(_ session: RunningSession, distance: [MetricSample], into digest: inout SessionDigest) {
        if let last = distance.last, last.value <= digest.meters * 1.05, digest.meters > 0 {
            var segment: [MetricSample] = []
            func flush() {
                guard segment.count >= 4 else { return }
                for seconds in curveDurations {
                    guard let best = SessionRecords.bestWindow(segment, span: Double(seconds), fixedTime: true),
                          best.meters / best.seconds <= 13 else { continue }
                    digest.distanceCurve[seconds] = max(digest.distanceCurve[seconds] ?? 0, best.meters)
                }
            }
            for sample in distance {
                if let previous = segment.last, sample.timestamp.timeIntervalSince(previous.timestamp) > 65 ||
                    session.pauses.contains(where: { $0.start < sample.timestamp && $0.end > previous.timestamp }) {
                    flush()
                    segment.removeAll(keepingCapacity: true)
                }
                segment.append(sample)
            }
            flush()
        }
        for effort in PowerProfile.best_efforts(session.powerSamples, start: session.startDate, end: session.endDate,
                                                pauses: session.pauses, durations: curveDurations.map(Double.init)) where effort.watts > 0 {
            digest.powerCurve[Int(effort.seconds)] = effort.watts
        }
    }

    private static func third_speeds(_ session: RunningSession, distance: [MetricSample]) -> [Double] {
        let active = SplitCalculator.active_intervals(start: session.startDate, end: session.endDate, pauses: session.pauses)
        let total = active.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) }
        guard total >= 600, distance.count >= 6 else { return [] }
        var cuts: [Date] = [session.startDate], elapsed = 0.0
        for (from, to) in active {
            let length = to.timeIntervalSince(from)
            while cuts.count < 3, elapsed + length >= total * Double(cuts.count) / 3 {
                cuts.append(from.addingTimeInterval(total * Double(cuts.count) / 3 - elapsed))
            }
            elapsed += length
        }
        cuts.append(session.endDate)
        guard cuts.count == 4 else { return [] }
        var index = 0
        let marks = cuts.map { date -> Double in
            while index + 1 < distance.count && distance[index + 1].timestamp <= date { index += 1 }
            guard index + 1 < distance.count, date > distance[0].timestamp else { return distance[index].value }
            let a = distance[index], b = distance[index + 1]
            return a.value + (b.value - a.value) * date.timeIntervalSince(a.timestamp) / b.timestamp.timeIntervalSince(a.timestamp)
        }
        return zip(marks, marks.dropFirst()).map { ($1 - $0) / (total / 3) }
    }

    private static func kilometer_paces(_ session: RunningSession, distance: [MetricSample]) -> [Double] {
        guard let last = distance.last, last.value >= 3_000 else { return [] }
        var result: [Double] = [], previous = session.startDate, target = 1_000.0, index = 0
        while target <= last.value, index + 1 < distance.count {
            while index + 1 < distance.count && distance[index + 1].value < target { index += 1 }
            guard index + 1 < distance.count else { break }
            let a = distance[index], b = distance[index + 1]
            let fraction = b.value > a.value ? max(0, (target - a.value) / (b.value - a.value)) : 0
            let crossing = a.timestamp.addingTimeInterval(b.timestamp.timeIntervalSince(a.timestamp) * fraction)
            let seconds = RunningMath.active_duration(start: previous, end: crossing, pauses: session.pauses)
            if seconds > 0 { result.append(seconds) }
            previous = crossing
            target += 1_000
        }
        return result
    }
}
