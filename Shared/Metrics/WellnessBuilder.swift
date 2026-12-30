import Foundation

/// Regroupe par jour les lectures brutes de Santé.
public enum WellnessBuilder {
    /// Une nuit appartient au jour du réveil : l'épisode d'au moins trois heures le plus long
    /// parmi ceux qui se terminent ce jour-là. Les siestes ne sont pas comptées.
    public static func days(segments: [SleepRecoveryMath.SleepSegment], hrv: [MetricSample], resting: [MetricSample],
                            respiratory: [MetricSample], wrist: [MetricSample], calendar: Calendar = .current) -> [WellnessDay] {
        var result: [Date: WellnessDay] = [:]
        func edit(_ day: Date, _ change: (inout WellnessDay) -> Void) {
            var value = result[day] ?? WellnessDay(day: day)
            change(&value)
            result[day] = value
        }
        let episodes = SleepRecoveryMath.episodes_from_segments(segments).filter { $0.duration >= SleepRecoveryMath.minEpisodeSeconds }
        var nights: [Date: SleepRecoveryMath.Episode] = [:]
        for episode in episodes {
            let day = calendar.startOfDay(for: episode.end)
            if let known = nights[day], known.totalSleepSeconds >= episode.totalSleepSeconds { continue }
            nights[day] = episode
        }
        for (day, night) in nights {
            edit(day) { value in
                value.sleepSeconds = night.totalSleepSeconds
                value.deepSeconds = night.stageSeconds["profond"]
                value.remSeconds = night.stageSeconds["paradoxal"]
                value.awakeSeconds = night.stageSeconds["éveillé"]
                value.wokeAt = night.end
                value.measuredAt = night.end
            }
        }
        /// Médiane pendant la nuit ; à défaut, médiane des mesures du jour si `daytime` l'autorise.
        /// `enoughNights` : à partir de ce nombre de nuits mesurées, le repli sur la journée est abandonné.
        func assign(_ samples: [MetricSample], daytime: Bool, enoughNights: Int = .max, _ keyPath: WritableKeyPath<WellnessDay, Double?>) {
            let sorted = samples.filter { $0.value.isFinite && $0.value > 0 }.sorted { $0.timestamp < $1.timestamp }
            guard !sorted.isEmpty else { return }
            defer {
                var latest: [Date: Date] = [:]
                for sample in sorted { latest[calendar.startOfDay(for: sample.timestamp)] = sample.timestamp }
                for (day, time) in latest where result[day] != nil { edit(day) { $0.measuredAt = max($0.measuredAt ?? time, time) } }
            }
            var night: [Date: [Double]] = [:], day: [Date: [Double]] = [:]
            let ordered = nights.sorted { $0.value.start < $1.value.start }
            var index = 0
            for sample in sorted {
                while index < ordered.count && ordered[index].value.end < sample.timestamp { index += 1 }
                if index < ordered.count, ordered[index].value.contains(sample.timestamp) { night[ordered[index].key, default: []].append(sample.value) }
                else if daytime { day[calendar.startOfDay(for: sample.timestamp), default: []].append(sample.value) }
            }
            if night.count >= enoughNights { day = [:] }
            for key in Set(night.keys).union(day.keys) {
                if let value = RunningMath.median(night[key] ?? day[key] ?? []) { edit(key) { $0[keyPath: keyPath] = value } }
            }
        }
        // La variabilité est bien plus basse en journée : mêler les deux ferait croire à une mauvaise récupération.
        assign(hrv, daytime: true, enoughNights: PersonalBaseline.minimumDays, \.hrv)
        assign(resting, daytime: true, \.restingHeart)
        assign(respiratory, daytime: false, \.respiratoryRate)
        assign(wrist, daytime: true, \.wristTemperature)
        return result.values.sorted { $0.day < $1.day }
    }
}
