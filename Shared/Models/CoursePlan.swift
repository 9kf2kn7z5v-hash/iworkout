import Foundation
import CoreLocation

/// La géométrie planifiée reste distincte des mesures d’une activité.
public struct CoursePin: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var elevation: Double?
    public var elapsed: Double?
    public var cue: String?
    public init(_ latitude: Double, _ longitude: Double, elevation: Double? = nil, elapsed: Double? = nil, cue: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
        self.elapsed = elapsed
        self.cue = cue
    }
    public var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    public var valid: Bool { CLLocationCoordinate2DIsValid(coordinate) && (elevation?.isFinite ?? true) }
    public func distance(to other: Self) -> Double {
        RunningMath.haversine_meters(from_lat: latitude, from_lon: longitude, to_lat: other.latitude, to_lon: other.longitude)
    }
}

public struct CoursePlan: Identifiable, Codable, Hashable, Sendable {
    public enum Strategy: String, Codable, CaseIterable, Sendable {
        case even = "Régulière", faster = "Accélération", slower = "Départ rapide"
        case grade = "Relief", past = "Ma séance", custom = "Par kilomètre"
    }
    public let id: UUID
    public var title: String
    public let pins: [CoursePin]
    public let meters: [Double]
    public let times: [Double]
    public let strategy: Strategy
    /// Altitudes issues d'un modèle de terrain, et non d'un capteur ou d'un fichier.
    public var modeledTerrain: Bool?
    public var total: Double { meters.last ?? 0 }
    public var duration: Double { times.last ?? 0 }
    public var valid: Bool {
        guard meters.count >= 2, meters.count == times.count, pins.isEmpty || pins.count == meters.count,
              meters.first == 0, times.first == 0, total <= 1_000_000, duration <= 604_800,
              pins.allSatisfy(\.valid) else { return false }
        return (1..<meters.count).allSatisfy { meters[$0] > meters[$0-1] && times[$0] > times[$0-1] }
    }

    /// En mode personnalisé, chaque valeur est une allure en s/km. Les autres
    /// stratégies répartissent exactement le budget de temps entre les tronçons.
    public init?(title: String, pins raw: [CoursePin], distance: Double, seconds: Double,
                 strategy: Strategy, splits: [Double] = []) {
        id = UUID()
        self.title = title
        self.strategy = strategy
        guard raw.count <= 100_000, raw.allSatisfy(\.valid), seconds.isFinite, seconds > 0 else { return nil }
        var points: [CoursePin] = []
        var d = [0.0]
        if raw.isEmpty {
            guard distance.isFinite, distance > 0, distance <= 1_000_000 else { return nil }
            d.append(distance)
        } else {
            for pin in raw {
                if let previous = points.last {
                    let step = previous.distance(to: pin)
                    guard step >= 0.1 else { continue }
                    d.append(d[d.count - 1] + step)
                }
                points.append(pin)
            }
        }
        guard let total = d.last, total > 0, total <= 1_000_000 else { return nil }
        if strategy == .grade && (points.isEmpty || points.contains { $0.elevation == nil }) { return nil }
        if strategy == .custom {
            guard splits.count == Int(ceil(total / 1000)), splits.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            // Les frontières de km doivent aussi exister dans le profil cible.
            var expanded = [0.0]
            var expandedPins = Array(points.prefix(1))
            for i in 1..<d.count {
                var boundary = (floor(d[i-1] / 1000) + 1) * 1000
                while boundary < d[i] {
                    expanded.append(boundary)
                    if !points.isEmpty {
                        let t = (boundary - d[i-1]) / (d[i] - d[i-1])
                        let a = points[i-1], b = points[i]
                        // L'altitude au passage du kilomètre se lit sur la même droite que la position.
                        let height = a.elevation.flatMap { low in b.elevation.map { low + t * ($0 - low) } }
                        expandedPins.append(CoursePin(a.latitude + t * (b.latitude - a.latitude), a.longitude + t * (b.longitude - a.longitude), elevation: height))
                    }
                    boundary += 1000
                }
                expanded.append(d[i])
                if !points.isEmpty { expandedPins.append(points[i]) }
            }
            d = expanded
            points = expandedPins
        } else if points.isEmpty {
            d = Array(stride(from: 0.0, to: total, by: 100.0)) + [total]
        }
        var t = [0.0]
        for i in 1..<d.count {
            let length = d[i] - d[i-1]
            let relative = (d[i] + d[i-1]) / (2 * total) - 0.5
            let increment: Double
            switch strategy {
            case .past:
                guard !points.isEmpty, let elapsed = points[i].elapsed, elapsed > t[i-1] else { return nil }
                increment = elapsed - t[i-1]
            case .even: increment = length
            case .faster: increment = length * (1 - 0.10 * relative)
            case .slower: increment = length * (1 + 0.10 * relative)
            case .grade:
                let rise = (points[i].elevation ?? 0) - (points[i-1].elevation ?? 0)
                increment = length * (1 + min(0.6, max(-0.15, 3 * rise / length)))
            case .custom: increment = length * splits[min(splits.count - 1, Int(d[i-1] / 1000))] / 1000
            }
            t.append(t[i-1] + increment)
        }
        self.pins = points
        meters = d
        let factor = strategy == .custom || strategy == .past ? 1 : seconds / t[t.count - 1]
        times = t.map { $0 * factor }
        if !valid { return nil }
    }

    private init(_ source: CoursePlan, title: String) {
        id = UUID()
        self.title = title
        pins = source.pins
        meters = source.meters
        times = source.times
        strategy = source.strategy
        modeledTerrain = source.modeledTerrain
    }
    public func copy(title: String) -> CoursePlan { CoursePlan(self, title: title) }

    public static func trace(_ session: RunningSession) -> [CoursePin] {
        let points = TrackSeries.normalized_points(session.gpsPoints)
        return points.compactMap { p in
            guard p.timestamp >= session.startDate, p.timestamp <= session.endDate,
                  !session.pauses.contains(where: { $0.start <= p.timestamp && p.timestamp < $0.end }) else { return nil }
            let paused = session.pauses.reduce(0.0) { $0 + max(0, min(p.timestamp, $1.end).timeIntervalSince(max(session.startDate, $1.start))) }
            return CoursePin(p.latitude, p.longitude, elevation: p.hasValidAltitude ? p.altitude : nil,
                             elapsed: p.timestamp.timeIntervalSince(session.startDate) - paused)
        }
    }

    private func interval(_ x: Double, in series: [Double]) -> Int {
        var lo = 0, hi = series.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if series[mid] <= x { lo = mid } else { hi = mid }
        }
        return lo
    }
    private func interpolate(_ x: Double, from a: [Double], to b: [Double]) -> Double {
        let i = interval(x, in: a)
        let fraction = min(1, max(0, (x - a[i]) / (a[i+1] - a[i])))
        return b[i] + fraction * (b[i+1] - b[i])
    }
    public func time(at meters: Double) -> Double { interpolate(meters, from: self.meters, to: times) }
    public func position(at seconds: Double) -> Double { interpolate(seconds, from: times, to: meters) }
    public func coordinate(at distance: Double) -> CLLocationCoordinate2D? {
        guard !pins.isEmpty else { return nil }
        let i = interval(distance, in: meters)
        let t = min(1, max(0, (distance - meters[i]) / (meters[i+1] - meters[i])))
        let a = pins[i], b = pins[i+1]
        return .init(latitude: a.latitude + t * (b.latitude - a.latitude), longitude: a.longitude + t * (b.longitude - a.longitude))
    }
    public struct Progress: Sendable {
        public let along, leadSeconds, leadMeters, remaining, targetPace: Double
        public let deviation, projection, requiredPace: Double?
        public let nextCue: String?
    }

    /// Projection sur les segments voisins de la distance parcourue, pour distinguer
    /// l’aller du retour et ne pas sauter à l’arrivée sur une boucle.
    public func progress(distance: Double, elapsed: Double, location: CoursePin?) -> Progress {
        var along = max(0, min(total, distance))
        var deviation: Double?
        if !pins.isEmpty, let location, location.valid {
            let window = max(200, 0.08 * along)
            let lower = interval(along - window, in: meters)
            let upper = interval(along + window, in: meters)
            let x = cos(location.latitude * .pi / 180) * 111195.0
            var best = Double.infinity
            for i in lower...upper {
                let a = pins[i], b = pins[i+1]
                let ax = (a.longitude - location.longitude) * x
                let ay = (a.latitude - location.latitude) * 111195
                let dx = (b.longitude - a.longitude) * x
                let dy = (b.latitude - a.latitude) * 111195
                let t = min(1, max(0, -(ax*dx + ay*dy) / max(0.001, dx*dx + dy*dy)))
                let error = hypot(ax + t*dx, ay + t*dy)
                let candidate = meters[i] + t * (meters[i+1] - meters[i])
                let score = error + 0.08 * abs(candidate - distance)
                if score < best {
                    best = score
                    deviation = error
                    if error < 50 { along = candidate } else { along = max(0, min(total, distance)) }
                }
            }
        }
        let remaining = total - along
        let next = interval(along, in: meters)
        let pace = 1000 * (times[next+1] - times[next]) / (meters[next+1] - meters[next])
        let cue = pins.indices.dropFirst(next+1).first(where: { pins[$0].cue != nil })
        let instruction = cue.flatMap { i in pins[i].cue.map { "\(Int(meters[i]-along)) m · " + $0 } }
        return Progress(along: along, leadSeconds: time(at: along) - elapsed,
                        leadMeters: along - position(at: elapsed), remaining: remaining, targetPace: pace,
                        deviation: deviation, projection: along >= 100 ? elapsed * total / along : nil,
                        requiredPace: duration > elapsed && remaining > 1 ? 1000 * (duration-elapsed) / remaining : nil,
                        nextCue: instruction)
    }

    public func matches(_ other: CoursePlan) -> Bool {
        guard !pins.isEmpty, !other.pins.isEmpty, abs(total - other.total) < total * 0.05 else { return false }
        var matches = 0
        for i in 0...40 {
            let f = Double(i)/40
            if let a = coordinate(at: total*f), let b = other.coordinate(at: other.total*f),
               CoursePin(a.latitude,a.longitude).distance(to: CoursePin(b.latitude,b.longitude)) < 100 { matches += 1 }
        }
        return matches >= 36
    }
}

public struct ActiveCourse: Codable, Sendable {
    public let plan: CoursePlan?
    public let updated: Date
    public init(_ plan: CoursePlan?) { self.plan = plan; updated = Date() }
    public static let key = "iWorkout.activeCourse.v1"
    public static func read(_ data: Data?) -> Self? {
        guard let data, let state = try? JSONDecoder().decode(Self.self, from: data),
              state.plan?.valid != false else { return nil }
        return state
    }
}

public enum CourseStorage {
    private static var folder: URL {
        StorageLocation.support.appendingPathComponent("iWorkout/Courses", isDirectory: true)
    }
    private static var activeURL: URL { folder.appendingPathComponent("current.json") }

    public static func active() -> ActiveCourse? { ActiveCourse.read(try? Data(contentsOf: activeURL)) }

    public static func setActive(_ state: ActiveCourse) throws {
        try prepare()
        try JSONEncoder().encode(state).write(to: activeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    public static func save(_ course: CoursePlan) throws {
        try prepare()
        let url = folder.appendingPathComponent(course.id.uuidString + ".course")
        try JSONEncoder().encode(course).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    public static func library() -> [CoursePlan] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "course" }.compactMap { url -> CoursePlan? in
            guard let data = try? Data(contentsOf: url), let plan = try? JSONDecoder().decode(CoursePlan.self, from: data), plan.valid else { return nil }
            return plan
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    /// Copie portant un nouvel identifiant : l'original reste en place.
    public static func duplicate(_ course: CoursePlan) throws -> CoursePlan {
        let copy = course.copy(title: course.title + " (copie)")
        try save(copy)
        return copy
    }
    /// Suppression définitive : l'écran demande toujours confirmation avant.
    public static func delete(_ id: UUID) throws {
        try FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString + ".course"))
    }
    private static func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
    }
}
