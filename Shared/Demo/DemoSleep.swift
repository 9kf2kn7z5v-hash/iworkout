#if DEBUG
import Foundation

/// Nuits simulées phase par phase pour les vérifications (builds Debug uniquement).
public enum DemoSleep {
    /// Trente nuits de cinq cycles, avec un temps « au lit » et une sieste la veille.
    public static func segments(now: Date = Date(), count: Int = 30, calendar: Calendar = .current) -> [SleepRecoveryMath.SleepSegment] {
        let cycle: [(String, Double)] = [("essentiel", 22), ("profond", 24), ("essentiel", 18), ("paradoxal", 20), ("éveillé", 3)]
        var result: [SleepRecoveryMath.SleepSegment] = []
        for back in 0..<count where back % 11 != 7 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)) else { continue }
            // Lancé tôt le matin, le jeu de données garde une dernière nuit déjà terminée.
            let shift = back == 0 ? min(0, now.timeIntervalSince(day) - 7.5 * 3_600) : 0
            let bed = day.addingTimeInterval(shift - 2_700 + 1_500 * sin(Double(back) * 1.7))
            var time = bed
            func add(_ stage: String, _ minutes: Double) {
                result.append(.init(start: time, end: time + minutes * 60, stageName: stage, sourceName: "Apple Watch simulée"))
                time += minutes * 60
            }
            add("éveillé", 9 + Double(back % 4) * 3)
            for turn in 0..<5 {
                // Avant-veille : levé 65 min puis rendormi, pour vérifier qu'il s'agit d'une seule nuit.
                if back == 2, turn == 4 { time += 65 * 60 }
                for (stage, minutes) in cycle {
                    // Trois nuits plus tôt : rendormi, avec un sommeil que Santé mesure sans en donner les phases.
                    let name = back == 3 && turn >= 3 && stage != "éveillé" ? "non spécifié" : stage
                    add(name, stage == "profond" ? minutes - Double(turn) * 5 : stage == "paradoxal" ? minutes + Double(turn) * 4 : stage == "éveillé" && turn == 2 ? 8 : minutes)
                }
            }
            result.append(.init(start: bed - 360, end: time + 420, stageName: "au lit", sourceName: "iPhone simulé"))
            if back == 1 { result.append(.init(start: day + 14 * 3_600, end: day + 14.4 * 3_600, stageName: "essentiel", sourceName: "Apple Watch simulée")) }
        }
        return result
    }

    /// Une mesure toutes les `step` minutes pendant la nuit.
    public static func series(_ night: SleepRecoveryMath.Episode, every step: Double, mean: Double, swing: Double) -> [MetricSample] {
        stride(from: 0, to: night.duration, by: step * 60).map { seconds in
            let share = seconds / night.duration
            return MetricSample(timestamp: night.start + seconds, value: mean + swing * (cos(share * 2 * .pi) * 0.6 + 0.4 * sin(seconds / 1_300)))
        }
    }
}
#endif
