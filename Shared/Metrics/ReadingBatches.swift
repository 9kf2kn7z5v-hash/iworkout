import Foundation

/// Répartit des séances en lots lus ensemble dans Santé.
///
/// Santé rend les mesures d'un lot mélangées : elles sont rendues à leur séance par leur date. Deux séances
/// trop proches (doublon d'une autre app, enchaînement) vont donc dans des lots différents.
public enum ReadingBatches {
    /// Santé rattache parfois à une séance une mesure commencée quelques minutes avant elle.
    public static let margin: TimeInterval = 1_200

    /// `sessions` va de la plus récente à la plus ancienne ; chaque lot garde cet ordre.
    public static func make<Item>(_ sessions: [Item], size: Int, interval: (Item) -> DateInterval) -> [[Item]] {
        var closed: [[Item]] = [], open: [[Item]] = []
        for item in sessions {
            let span = interval(item)
            let place = open.firstIndex { batch in batch.allSatisfy { other in
                let known = interval(other)
                return span.end.addingTimeInterval(margin) < known.start || known.end.addingTimeInterval(margin) < span.start
            } }
            if let place {
                open[place].append(item)
                if open[place].count >= max(1, size) { closed.append(open.remove(at: place)) }
            } else if size <= 1 {
                closed.append([item])
            } else {
                open.append([item])
            }
        }
        return closed + open
    }

    /// Séance à laquelle rendre une mesure : celle qu'elle recouvre, sinon la plus proche.
    /// `starts` et `ends` décrivent des séances disjointes, dans l'ordre chronologique.
    public static func owner(from start: Date, to end: Date, starts: [Date], ends: [Date]) -> Int? {
        guard !starts.isEmpty else { return nil }
        var low = 0, high = ends.count
        // Première séance qui se termine après le début de la mesure.
        while low < high {
            let middle = (low + high) / 2
            if ends[middle] < start { low = middle + 1 } else { high = middle }
        }
        guard low < starts.count else { return starts.count - 1 }
        guard low > 0, starts[low] > end else { return low }
        return starts[low].timeIntervalSince(end) <= start.timeIntervalSince(ends[low - 1]) ? low : low - 1
    }
}
