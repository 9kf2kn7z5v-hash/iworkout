import Foundation

/// Déroulé d'une séance image par image : position, temps actif et distance réellement mesurés.
/// Les pauses sont sautées ; aucune ligne n'est inventée entre deux portions sans signal.
public struct RouteReplay: Sendable {
    public struct Frame: Sendable {
        /// Portion en cours et nombre de ses positions déjà parcourues.
        public let line: Int
        public let count: Int
        public let position: TrackCoordinate
        public let activeSeconds: Double
        public let meters: Double?
        public let heart: Double?
    }

    public let geometry: RouteGeometry
    public let frames: [Frame]

    public init?(_ session: RunningSession, frames total: Int) {
        guard total >= 2, let geometry = RouteGeometry(points: session.gpsPoints, activityTypeName: session.activityTypeName), geometry.hasTimes,
              let first = geometry.lines.first?.times.first, let last = geometry.lines.last?.times.last, last > first else { return nil }
        self.geometry = geometry
        // Instants actifs, pauses retirées et réunies si elles se recouvrent.
        var active: [DateInterval] = [], cursor = first
        for pause in session.pauses.sorted(by: { $0.start < $1.start }) where pause.end > cursor && pause.start < last {
            if pause.start > cursor { active.append(DateInterval(start: cursor, end: pause.start)) }
            cursor = max(cursor, pause.end)
        }
        if cursor < last { active.append(DateInterval(start: cursor, end: last)) }
        let duration = active.reduce(0) { $0 + $1.duration }
        guard duration > 0 else { return nil }
        let distance = EditDistanceAxis(session: session), heart = session.heartRateSamples.sorted { $0.timestamp < $1.timestamp }
        let hasDistance = distance.samples.count >= 2
        var span = 0, before = 0.0, line = 0, index = 0, beat = 0
        var result: [Frame] = []
        for step in 0..<total {
            let elapsed = duration * Double(step) / Double(total - 1)
            while span < active.count - 1, before + active[span].duration < elapsed { before += active[span].duration; span += 1 }
            let date = min(last, active[span].start.addingTimeInterval(elapsed - before))
            while line < geometry.lines.count - 1, let next = geometry.lines[line + 1].times.first, next <= date { line += 1; index = 0 }
            let track = geometry.lines[line]
            while index < track.times.count - 1, track.times[index + 1] <= date { index += 1 }
            var position = track.coordinates[index]
            if index + 1 < track.times.count, date > track.times[index] {
                let t = date.timeIntervalSince(track.times[index]) / track.times[index + 1].timeIntervalSince(track.times[index]), next = track.coordinates[index + 1]
                position = TrackCoordinate(latitude: position.latitude + t * (next.latitude - position.latitude), longitude: position.longitude + t * (next.longitude - position.longitude))
            }
            while beat < heart.count - 1, heart[beat + 1].timestamp <= date { beat += 1 }
            let bpm = heart.indices.contains(beat) && abs(heart[beat].timestamp.timeIntervalSince(date)) <= 20 ? heart[beat].value : nil
            result.append(Frame(line: line, count: index + 1, position: position, activeSeconds: elapsed, meters: hasDistance ? distance.meters(at: date) : nil, heart: bpm))
        }
        // Les totaux déclarés font foi à l'arrivée : la vidéo finit sur les chiffres de la fiche.
        let scale = session.activeDuration > 0 ? session.activeDuration / duration : 1
        let final = result.last?.meters ?? 0, ratio = final > 0 && session.distanceMeters > 0 ? session.distanceMeters / final : 1
        self.frames = result.map { Frame(line: $0.line, count: $0.count, position: $0.position, activeSeconds: $0.activeSeconds * scale,
                                         meters: $0.meters.map { $0 * ratio }, heart: $0.heart) }
    }
}
