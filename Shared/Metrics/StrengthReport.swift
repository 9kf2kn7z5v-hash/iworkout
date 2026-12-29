import Foundation

/// Chiffres d'une séance de musculation. Rien n'est estimé : un poids non noté ne compte pas pour zéro,
/// il manque.
public struct StrengthReport: Sendable, Equatable {
    public struct Part: Sendable, Equatable, Identifiable {
        public let muscle: Muscle
        public let sets: Int
        public let reps: Int
        /// Kilos soulevés dans les séries notées ; nil si aucune ne l'est.
        public let volume: Double?
        public let heaviest: Double?
        public var id: Muscle { muscle }
    }

    /// Série replacée dans la séance.
    public struct Line: Sendable, Equatable, Identifiable {
        public let entry: StrengthSet
        /// Rang parmi les séries du même muscle.
        public let rank: Int
        public let work: TimeInterval?
        /// Repos jusqu'à la série suivante, pauses déduites ; nil après la dernière.
        public let rest: TimeInterval?
        public let peak: Double?
        /// Baisse de la fréquence cardiaque pendant ce repos.
        public let drop: Double?
        public var id: UUID { entry.id }
    }

    public let parts: [Part]
    public let lines: [Line]
    public let sets: Int
    public let reps: Int
    public let volume: Double?
    /// Séries dont le poids et les répétitions sont notés.
    public let weighed: Int
    public let work: TimeInterval?
    public let meanRest: TimeInterval?
    public let meanDrop: Double?
    public var hasTimes: Bool { work != nil }

    public init(_ log: StrengthLog, heart: [MetricSample] = [], pauses: [PauseInterval] = []) {
        parts = log.muscles.map { muscle in
            let own = log.sets.filter { $0.muscle == muscle }, volumes = own.compactMap(\.volume)
            return Part(muscle: muscle, sets: own.count, reps: own.compactMap(\.reps).reduce(0, +),
                        volume: volumes.isEmpty ? nil : volumes.reduce(0, +), heaviest: own.compactMap(\.kilos).max())
        }
        func active(_ start: Date, _ end: Date) -> TimeInterval {
            let paused = pauses.reduce(0.0) { $0 + max(0, min(end, $1.end).timeIntervalSince(max(start, $1.start))) }
            return max(0, end.timeIntervalSince(start) - paused)
        }
        func beats(_ start: Date, _ end: Date) -> [Double] {
            var low = 0, high = heart.count
            while low < high {
                let mid = (low + high) / 2
                if heart[mid].timestamp < start { low = mid + 1 } else { high = mid }
            }
            return heart[low...].prefix { $0.timestamp <= end }.map(\.value)
        }
        var ranks: [Muscle: Int] = [:], lines: [Line] = []
        for (index, set) in log.sets.enumerated() {
            ranks[set.muscle, default: 0] += 1
            let next = index + 1 < log.sets.count ? log.sets[index + 1].start : nil
            var work: TimeInterval?, rest: TimeInterval?, peak: Double?, drop: Double?
            if let start = set.start, let end = set.end {
                work = active(start, end)
                // Le cœur réagit avec retard : son maximum arrive souvent juste après la série.
                let limit = min(next ?? .distantFuture, end.addingTimeInterval(15))
                peak = beats(start, limit).max()
                if let next, next > end {
                    rest = active(end, next)
                    if let peak, next.timeIntervalSince(end) >= 30, let low = beats(end, next).min(), peak >= low { drop = peak - low }
                }
            }
            lines.append(Line(entry: set, rank: ranks[set.muscle] ?? 1, work: work, rest: rest, peak: peak, drop: drop))
        }
        self.lines = lines
        sets = log.sets.count
        reps = log.sets.compactMap(\.reps).reduce(0, +)
        let volumes = log.sets.compactMap(\.volume)
        weighed = volumes.count
        volume = volumes.isEmpty ? nil : volumes.reduce(0, +)
        let works = lines.compactMap(\.work)
        work = works.isEmpty ? nil : works.reduce(0, +)
        meanRest = RunningMath.mean(lines.compactMap(\.rest))
        meanDrop = RunningMath.mean(lines.compactMap(\.drop))
    }
}

/// Séances de musculation dans le temps : comparaison d'un muscle d'une fois à l'autre et volume par semaine.
public struct StrengthHistory: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        /// Clé du journal : la même pour la séance et sa copie dans Santé.
        public let id: UUID
        public let date: Date
        public let log: StrengthLog
        public init(id: UUID, date: Date, log: StrengthLog) { self.id = id; self.date = date; self.log = log }
    }

    public struct Step: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let date: Date
        public let part: StrengthReport.Part
    }

    /// Du plus ancien au plus récent.
    public let items: [Item]

    public init(_ items: [Item] = []) {
        var seen = Set<UUID>()
        self.items = items.filter { !$0.log.isEmpty && seen.insert($0.id).inserted }.sorted { $0.date < $1.date }
    }

    public var isEmpty: Bool { items.isEmpty }

    /// Séances où le muscle a été travaillé.
    public func steps(_ muscle: Muscle) -> [Step] {
        items.compactMap { item in
            StrengthReport(item.log).parts.first { $0.muscle == muscle }.map { Step(id: item.id, date: item.date, part: $0) }
        }
    }

    /// Fois précédente du même muscle avec des séries, avant une séance.
    public func previous(_ muscle: Muscle, before date: Date, excluding id: UUID) -> Step? {
        steps(muscle).last { $0.date < date && $0.id != id && $0.part.sets > 0 }
    }

    /// Poids le plus lourd noté pour ce muscle avant une séance.
    public func record(_ muscle: Muscle, before date: Date, excluding id: UUID) -> Double? {
        steps(muscle).filter { $0.date < date && $0.id != id }.compactMap(\.part.heaviest).max()
    }

    /// Séries par muscle pendant un intervalle.
    public func sets(in interval: DateInterval) -> [Muscle: Int] {
        var result: [Muscle: Int] = [:]
        for item in items where item.date >= interval.start && item.date < interval.end {
            for set in item.log.sets { result[set.muscle, default: 0] += 1 }
        }
        return result
    }

    public func sessions(in interval: DateInterval) -> Int { items.filter { $0.date >= interval.start && $0.date < interval.end }.count }

    /// Jours écoulés depuis la dernière séance du muscle ; nil s'il n'a jamais été noté.
    public func days_since(_ muscle: Muscle, now: Date, calendar: Calendar = .current) -> Int? {
        guard let last = items.last(where: { $0.date <= now && $0.log.muscles.contains(muscle) }) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: last.date), to: calendar.startOfDay(for: now)).day
    }
}
