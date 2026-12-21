import Foundation

/// Métrique de la carte allure/vitesse (IW-UI-01-C04 §4) : les deux
/// représentations proviennent des mêmes données valides, avec conversion
/// mathématique correcte quand une seule série est réellement enregistrée.
public enum PaceSpeedMetric: String, CaseIterable, Codable, Sendable, Identifiable {
    case pace
    case speed

    public var id: String { rawValue }

    public var label: String {
        if self == .pace {
            return "Allure"
        }
        return "Vitesse"
    }
}

/// Résolution de la série affichée pour la métrique allure ou vitesse :
/// - priorité à la série RÉELLEMENT enregistrée (allure dérivée du tracé GPS,
///   vitesse HealthKit runningSpeed) ;
/// - sinon conversion exacte depuis l'autre série :
///   vitesse km/h = 3600 / allure s/km ; allure s/km = 3600 / vitesse km/h.
/// Jamais de mélange ni d'invention : la provenance est retournée telle quelle.
public enum PaceSpeedSeries {

    /// Provenance de la série résolue (affichée en pied de carte).
    public enum Source: String, Sendable {
        case recordedPace
        case recordedSpeed
        case derivedFromPace
        case derivedFromSpeed

        public func label(unitSystem: UnitSystem) -> String {
            var result = ""
            if self == .recordedPace {
                result = "Dérivée du tracé GPS (pas de série de vitesse enregistrée pour cette séance)"
            } else if self == .recordedSpeed {
                result = "HealthKit — vitesse de course (runningSpeed)"
            } else if self == .derivedFromPace {
                result = "Convertie depuis l'allure du tracé GPS (v = 3600 / a)"
            } else {
                result = "Convertie depuis la vitesse HealthKit (a = 3600 / v)"
            }
            return result
        }
    }

    /// Points préparés (temps écoulé + km cumulés réels) et statistiques de la
    /// métrique demandée (stats sur la série source complète, avant décimation).
    public static func resolve(
        session: RunningSession,
        metric: PaceSpeedMetric,
        kmLookup: KMLookup,
        sessionStart: Date
    ) -> (points: [MetricChartPoint], stats: ChartSeriesStats?, source: Source) {
        if metric == .speed {
            if !session.runningSpeedSamples.isEmpty {
                let samples = session.runningSpeedSamples
                return (
                    points: prepare(samples, kmLookup: kmLookup, sessionStart: sessionStart),
                    stats: stats(of: samples.map(\.value)),
                    source: .recordedSpeed
                )
            }
            let converted = convert_pace_to_speed_kmh(session.paceSamples)
            return (
                points: prepare(converted, kmLookup: kmLookup, sessionStart: sessionStart),
                stats: stats(of: converted.map(\.value)),
                source: .derivedFromPace
            )
        }
        if !session.paceSamples.isEmpty {
            let samples = session.paceSamples
            return (
                points: prepare(samples, kmLookup: kmLookup, sessionStart: sessionStart),
                stats: stats(of: samples.map(\.value)),
                source: .recordedPace
            )
        }
        let converted = convert_speed_to_pace_sec_per_km(session.runningSpeedSamples)
        return (
            points: prepare(converted, kmLookup: kmLookup, sessionStart: sessionStart),
            stats: stats(of: converted.map(\.value)),
            source: .derivedFromSpeed
        )
    }

    /// Vitesse km/h depuis l'allure s/km (3600 / a) ; allures non positives écartées.
    public static func convert_pace_to_speed_kmh(_ paceSamples: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in paceSamples {
            if sample.value > 0 {
                result.append(MetricSample(timestamp: sample.timestamp, value: 3600.0 / sample.value))
            }
        }
        return result
    }

    /// Allure s/km depuis la vitesse m/s (a = 1000 / v) ; vitesses non positives écartées.
    public static func convert_speed_to_pace_sec_per_km(_ speedSamplesMs: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in speedSamplesMs {
            if sample.value > 0 {
                result.append(MetricSample(timestamp: sample.timestamp, value: 1000.0 / sample.value))
            }
        }
        return result
    }

    // MARK: - Internes

    /// Décime à moins de 1000 points (même règle que les autres séries de graphique).
    private static func prepare(_ samples: [MetricSample], kmLookup: KMLookup, sessionStart: Date) -> [MetricChartPoint] {
        let step = max(1, samples.count / 1000)
        var prepared: [ChartSeriesPoint] = []
        var index = 0
        while index < samples.count {
            if index % step == 0 {
                let sample = samples[index]
                let km = kmLookup.km(at: sample.timestamp)
                prepared.append(ChartSeriesPoint(id: index, timestamp: sample.timestamp, km: km, value: sample.value))
            }
            index += 1
        }
        return MetricChartSeries.prepare(prepared, sessionStart: sessionStart)
    }

    private static func stats(of values: [Double]) -> ChartSeriesStats? {
        var result: ChartSeriesStats?
        if values.count > 0 {
            let total = values.reduce(0, +)
            result = ChartSeriesStats(min: values.min()!, mean: total / Double(values.count), max: values.max()!)
        }
        return result
    }
}
