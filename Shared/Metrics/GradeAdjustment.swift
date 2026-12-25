import Foundation

/// Effet de la pente sur l'effort de course.
///
/// Définition : allure plate de même coût énergétique que l'allure courue en pente.
/// Source : Minetti et coll., J. Appl. Physiol. 93, 2002. Le coût a été mesuré en
/// laboratoire de −45 % à +45 % :
///   C(i) = 155,4·i⁵ − 30,4·i⁴ − 43,3·i³ + 46,3·i² + 19,5·i + 3,6  (J/kg/m)
/// En montée, le facteur est C(i)/C(0). En descente, seule la moitié de l'économie
/// mesurée est retenue : le freinage et la technique empêchent de la convertir
/// entièrement en vitesse sur route. Ce choix est propre à iWorkout.
/// Limites : ni la surface, ni le vent, ni la technique individuelle ne sont modélisés.
public enum GradeAdjustment {
    public static let formulaVersion = 2
    public static let maximumGrade = 0.45
    /// Longueur visée d'un tronçon : plus court, le bruit de l'altitude domine la pente.
    public static let sliceMeters = 60.0

    public struct Slice: Sendable, Equatable {
        public let start: Date
        public let end: Date
        public let meters: Double
        public let climb: Double
        public var seconds: Double { end.timeIntervalSince(start) }
        public var grade: Double { meters > 0 ? climb / meters : 0 }
        public var equivalentMeters: Double { meters * GradeAdjustment.factor(grade) }

        public init(start: Date, end: Date, meters: Double, climb: Double) {
            self.start = start
            self.end = end
            self.meters = meters
            self.climb = climb
        }
    }

    /// Coût énergétique en J/kg/m.
    public static func cost(_ grade: Double) -> Double {
        let i = min(maximumGrade, max(-maximumGrade, grade.isFinite ? grade : 0))
        return ((((155.4 * i - 30.4) * i - 43.3) * i + 46.3) * i + 19.5) * i + 3.6
    }

    /// Mètres plats équivalents pour un mètre parcouru à cette pente.
    public static func factor(_ grade: Double) -> Double {
        let ratio = cost(grade) / 3.6
        return grade < 0 && ratio < 1 ? 1 - (1 - ratio) / 2 : ratio
    }

    /// Tronçons d'environ 60 m. Les altitudes sont moyennées sur une fenêtre de temps
    /// centrée, et rien n'est relié à travers une pause, un saut GPS ou un trou de mesure.
    public static func slices(_ raw: [GPSSample], pauses: [PauseInterval] = [], length: Double = sliceMeters) -> [Slice] {
        let points = TrackSeries.normalized_points(raw).filter { $0.hasValidAltitude && (0...50).contains($0.horizontalAccuracy) }
        guard points.count >= 2 else { return [] }
        let altitude = smoothed_altitudes(points)
        let stops = pauses.sorted { $0.start < $1.start }
        var pause = 0
        var result: [Slice] = []
        var origin = 0
        var meters = 0.0
        for index in 1..<points.count {
            let previous = points[index - 1], point = points[index]
            let seconds = point.timestamp.timeIntervalSince(previous.timestamp)
            let step = RunningMath.haversine_meters(from_lat: previous.latitude, from_lon: previous.longitude,
                                                    to_lat: point.latitude, to_lon: point.longitude)
            while pause < stops.count && stops[pause].end <= previous.timestamp { pause += 1 }
            let paused = pause < stops.count && stops[pause].start < point.timestamp
            if seconds <= 0 || seconds > 30 || step > 13 * seconds || paused {
                origin = index
                meters = 0
                continue
            }
            meters += step
            if meters >= length {
                result.append(Slice(start: points[origin].timestamp, end: point.timestamp, meters: meters,
                                    climb: altitude[index] - altitude[origin]))
                origin = index
                meters = 0
            }
        }
        // Un reliquat trop court fausserait la pente : il est compté comme plat.
        if meters > 5, let last = points.last {
            result.append(Slice(start: points[origin].timestamp, end: last.timestamp, meters: meters,
                                climb: meters >= length / 2 ? altitude[points.count - 1] - altitude[origin] : 0))
        }
        return result
    }

    /// Facteur moyen d'un parcours, pondéré par la distance. Nil si l'altitude ne couvre rien.
    public static func mean_factor(_ slices: [Slice]) -> Double? {
        let meters = slices.reduce(0) { $0 + $1.meters }
        guard meters > 100 else { return nil }
        return slices.reduce(0) { $0 + $1.equivalentMeters } / meters
    }

    /// Distance plate de même effort. Nil si l'altitude couvre moins de 80 % de la distance.
    public static func equivalent_meters(_ meters: Double, slices: [Slice]) -> Double? {
        let covered = slices.reduce(0) { $0 + $1.meters }
        guard meters > 0, covered >= 0.8 * meters, let factor = mean_factor(slices) else { return nil }
        return meters * factor
    }

    public static func equivalent_meters(_ session: RunningSession) -> Double? {
        equivalent_meters(session.distanceMeters, slices: slices(session))
    }

    /// Tronçons d'une séance, recalés sur le dénivelé mesuré par l'altimètre quand il existe :
    /// le lissage de l'altitude GPS efface une partie des montées courtes.
    public static func slices(_ session: RunningSession) -> [Slice] {
        calibrated(slices(session.gpsPoints, pauses: session.pauses),
                   ascent: session.hkElevationAscendedMeters, descent: session.hkElevationDescendedMeters)
    }

    static func calibrated(_ slices: [Slice], ascent: Double?, descent: Double?) -> [Slice] {
        func scale(_ official: Double?, _ measured: Double) -> Double {
            guard let official, official.isFinite, official >= 0, measured >= 5 else { return 1 }
            // Au-delà, les deux sources se contredisent : le profil n'est pas déformé davantage.
            return min(2, max(0.5, official / measured))
        }
        let up = scale(ascent, slices.reduce(0) { $0 + max(0, $1.climb) })
        let down = scale(descent, slices.reduce(0) { $0 + max(0, -$1.climb) })
        guard up != 1 || down != 1 else { return slices }
        return slices.map { Slice(start: $0.start, end: $0.end, meters: $0.meters, climb: $0.climb * ($0.climb > 0 ? up : down)) }
    }

    /// Mètres plats comptés pour un mètre gravi, selon la convention du kilomètre-effort.
    public static let effortMetersPerClimbedMeter = 10.0

    /// Distance équivalente à plat au sens du kilomètre-effort : distance + dénivelé positif × 10.
    /// C'est la convention des coureurs (100 m de montée valent 1 km de plat). Elle ne déduit rien
    /// des descentes et n'est donc jamais inférieure à la distance courue.
    public static func effort_meters(_ meters: Double, ascent: Double?) -> Double? {
        guard meters > 0, meters.isFinite, let ascent, ascent.isFinite, ascent >= 0 else { return nil }
        return meters + ascent * effortMetersPerClimbedMeter
    }

    /// Dénivelé de l'altimètre d'abord, estimation GPS sinon.
    public static func effort_meters(_ session: RunningSession) -> Double? {
        let official = session.hkElevationAscendedMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        return effort_meters(session.distanceMeters, ascent: official ?? {
            let segments = ElevationAnalyzer.gps_segments(TrackSeries.normalized_points(session.gpsPoints))
            return segments.isEmpty ? nil : segments.reduce(0) { $0 + max(0, $1.delta) }
        }())
    }

    static func smoothed_altitudes(_ points: [GPSSample], window: TimeInterval = 16) -> [Double] {
        var result = [Double](repeating: 0, count: points.count)
        var low = 0, high = 0, sum = 0.0
        for index in points.indices {
            let time = points[index].timestamp
            while high < points.count && points[high].timestamp.timeIntervalSince(time) <= window / 2 {
                sum += points[high].altitude
                high += 1
            }
            while time.timeIntervalSince(points[low].timestamp) > window / 2 {
                sum -= points[low].altitude
                low += 1
            }
            result[index] = sum / Double(max(1, high - low))
        }
        return result
    }
}

/// Montée repérée dans un profil : au moins 15 m gagnés et 3 % de pente moyenne.
public struct Climb: Identifiable, Hashable, Codable, Sendable {
    public let startMeters: Double
    public let endMeters: Double
    public let gain: Double
    /// Durée réelle si la montée vient d'une séance, nil sur un parcours à venir.
    public let seconds: Double?
    /// Plus forte pente tenue sur environ 100 m.
    public let steepest: Double
    public var id: Double { startMeters }
    public var length: Double { endMeters - startMeters }
    public var grade: Double { length > 0 ? gain / length : 0 }
    /// Vitesse ascensionnelle en m/h.
    public var ascentRate: Double? { seconds.flatMap { $0 > 0 ? gain / $0 * 3600 : nil } }

    public init(startMeters: Double, endMeters: Double, gain: Double, seconds: Double?, steepest: Double) {
        self.startMeters = startMeters
        self.endMeters = endMeters
        self.gain = gain
        self.seconds = seconds
        self.steepest = steepest
    }
}

public enum ClimbDetector {
    public static let minimumGain = 15.0
    public static let minimumGrade = 0.03
    /// Une montée se termine quand le profil redescend de plus de 8 m ou stagne sur 400 m.
    public static let toleratedDrop = 8.0
    public static let toleratedPlateau = 400.0

    public struct Vertex: Sendable {
        public let meters: Double
        public let altitude: Double
        public let time: Date?

        public init(meters: Double, altitude: Double, time: Date? = nil) {
            self.meters = meters
            self.altitude = altitude
            self.time = time
        }
    }

    public static func climbs(_ profile: [Vertex]) -> [Climb] {
        let points = profile.filter { $0.meters.isFinite && $0.altitude.isFinite }
        guard points.count >= 2 else { return [] }
        var result: [Climb] = []
        var low = 0, top = 0

        func close() {
            defer { low = top }
            // Les mètres plats du début ne font pas partie de la montée.
            var first = low
            while first + 1 < top, points[first + 1].altitude - points[first].altitude < 0.01 * (points[first + 1].meters - points[first].meters) { first += 1 }
            let gain = points[top].altitude - points[first].altitude
            let length = points[top].meters - points[first].meters
            guard gain >= minimumGain, length > 0, gain / length >= minimumGrade else { return }
            var steepest = gain / length
            var tail = first
            for head in first...top {
                while points[head].meters - points[tail].meters > 160, tail < head { tail += 1 }
                let span = points[head].meters - points[tail].meters
                if span >= 90 { steepest = max(steepest, (points[head].altitude - points[tail].altitude) / span) }
            }
            let seconds = points[first].time.flatMap { start in points[top].time.map { $0.timeIntervalSince(start) } }
            result.append(Climb(startMeters: points[first].meters, endMeters: points[top].meters, gain: gain,
                                seconds: seconds, steepest: steepest))
        }

        for index in points.indices.dropFirst() {
            let point = points[index]
            if point.altitude > points[top].altitude {
                top = index
            } else if points[top].altitude - point.altitude > toleratedDrop
                        || (point.meters - points[top].meters > toleratedPlateau && top > low) {
                if top > low { close() }
                low = index
                top = index
            } else if point.altitude <= points[low].altitude && top == low {
                low = index
                top = index
            }
        }
        if top > low { close() }
        return result
    }

    public static func climbs(_ slices: [GradeAdjustment.Slice]) -> [Climb] {
        guard let first = slices.first else { return [] }
        var meters = 0.0, altitude = 0.0
        var vertices = [Vertex(meters: 0, altitude: 0, time: first.start)]
        for slice in slices {
            meters += slice.meters
            altitude += slice.climb
            vertices.append(Vertex(meters: meters, altitude: altitude, time: slice.end))
        }
        return climbs(vertices)
    }
}
