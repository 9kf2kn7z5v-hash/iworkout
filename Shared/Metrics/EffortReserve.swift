import Foundation

/// Réserve disponible au-dessus de la vitesse critique (D′), suivie tout au long de la séance.
///
/// Forme différentielle du modèle W′bal de Skiba, appliquée à la vitesse équivalente à plat :
/// au-dessus de la vitesse critique, la réserve baisse de la distance excédentaire ; en
/// dessous, elle remonte d'autant plus vite que l'allure est lente et que la réserve est vide.
/// Les pauses comptent comme de la récupération.
public struct EffortReserve: Sendable {
    public struct Point: Identifiable, Sendable {
        /// Temps actif écoulé.
        public let active: Double
        /// Part restante, de 0 à 1.
        public let remaining: Double
        public var id: Double { active }
    }

    static let step = 15.0

    public let critical: PhysiologyProfile.Critical
    public let points: [Point]
    public let secondsAbove: Double
    /// La réserve est passée sous zéro : la vitesse critique ou la réserve est sous-estimée.
    public let isExceeded: Bool
    public var lowest: Point? { points.min { $0.remaining < $1.remaining } }

    /// Nil sans distance continue, ou si la séance passe moins de deux minutes au-dessus du seuil.
    public init?(_ session: RunningSession, critical: PhysiologyProfile.Critical) {
        guard critical.value > 0, critical.reserve > 0 else { return nil }
        let distance = DistanceSeriesResolver.resolve(session).samples.filter { $0.timestamp >= session.startDate && $0.timestamp <= session.endDate }
        guard distance.count >= 3 else { return nil }
        let slices = GradeAdjustment.slices(session)
        self.critical = critical

        var result: [Point] = [Point(active: 0, remaining: 1)]
        var left = critical.reserve, above = 0.0, elapsed = 0.0, exceeded = false
        var cursor = 0, slice = 0, previousEnd = session.startDate
        func meters(at date: Date) -> Double? {
            while cursor + 1 < distance.count && distance[cursor + 1].timestamp <= date { cursor += 1 }
            if cursor == distance.count - 1 { return date.timeIntervalSince(distance[cursor].timestamp) <= 5 ? distance[cursor].value : nil }
            guard distance[cursor].timestamp <= date else { return nil }
            let a = distance[cursor], b = distance[cursor + 1], gap = b.timestamp.timeIntervalSince(a.timestamp)
            guard gap > 0, gap <= 65 else { return nil }
            return a.value + (b.value - a.value) * date.timeIntervalSince(a.timestamp) / gap
        }
        func recover(_ speed: Double, _ seconds: Double) {
            // Solution exacte sur le pas : stable quelle que soit sa durée.
            left = critical.reserve - (critical.reserve - left) * exp(-(critical.value - speed) * seconds / critical.reserve)
        }
        for (from, to) in SplitCalculator.active_intervals(start: session.startDate, end: session.endDate, pauses: session.pauses) {
            if from > previousEnd { recover(0, from.timeIntervalSince(previousEnd)) }
            var start = from
            while start < to {
                let finish = min(to, start.addingTimeInterval(Self.step))
                let seconds = finish.timeIntervalSince(start)
                defer { start = finish }
                elapsed += seconds
                guard seconds >= 5, let a = meters(at: start), let b = meters(at: finish), b >= a else { continue }
                while slice < slices.count && slices[slice].end <= start { slice += 1 }
                var index = slice, raw = 0.0, flat = 0.0
                while index < slices.count && slices[index].start < finish {
                    raw += slices[index].meters
                    flat += slices[index].equivalentMeters
                    index += 1
                }
                let speed = (b - a) / seconds * (raw > 30 ? flat / raw : 1)
                // Au-delà de 8 m/s, c'est un saut du signal.
                guard speed <= 8 else { continue }
                if speed > critical.value {
                    left -= (speed - critical.value) * seconds
                    above += seconds
                    if left < 0 { exceeded = true; left = 0 }
                } else {
                    recover(speed, seconds)
                }
                result.append(Point(active: elapsed, remaining: left / critical.reserve))
            }
            previousEnd = to
        }
        guard above >= 120, result.count >= 8 else { return nil }
        points = result
        secondsAbove = above
        isExceeded = exceeded
    }
}
