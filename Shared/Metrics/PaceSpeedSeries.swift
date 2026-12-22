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
        let pace = SessionChartData.effective_pace_series(session)
        let speed = session.runningSpeedSamples.compactMap { sample -> MetricSample? in
            guard sample.value.isFinite, sample.value > 0 else { return nil }
            let kmh = sample.value * 3.6
            guard kmh.isFinite else { return nil }
            return MetricSample(timestamp: sample.timestamp, value: kmh)
        }
        let samples: [MetricSample]
        let source: Source
        // La vitesse mesurée est prioritaire pour les activités Santé.
        // Une différence de distance sur de longs intervalles ne décrit pas
        // l'allure instantanée, même si elle produit une valeur plausible.
        let measuredPace = convert_speed_to_pace_sec_per_km(session.runningSpeedSamples)
        let isHealthImport = session.sourceDevice == HealthWorkoutImporter.sourceDevice
        let reliablePace = isHealthImport && !SessionChartData.distance_axis_is_usable(
            DistanceSeriesResolver.resolve(session).samples, start: session.startDate, end: session.endDate
        ) ? [] : pace
        if metric == .speed {
            samples = !speed.isEmpty ? speed : convert_pace_to_speed_kmh(reliablePace)
            source = speed.isEmpty ? .derivedFromPace : .recordedSpeed
        } else {
            samples = !measuredPace.isEmpty ? measuredPace : reliablePace
            source = measuredPace.isEmpty ? .recordedPace : .derivedFromSpeed
        }
        var statistics = stats(of: samples.map(\.value))
        // La moyenne de séance est distance / temps actif. Une moyenne
        // arithmétique des allures instantanées varie avec la fréquence de lecture.
        let average = metric == .pace ? session.avgPaceSecPerKm : session.avgSpeedKmh
        if let current = statistics, let average, average.isFinite, average > 0 {
            statistics = ChartSeriesStats(min: current.min, mean: average, max: current.max)
        }
        return (prepare(samples, kmLookup: kmLookup, sessionStart: sessionStart), statistics, source)
    }

    /// Vitesse km/h depuis l'allure s/km (3600 / a) ; allures non positives écartées.
    public static func convert_pace_to_speed_kmh(_ paceSamples: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in paceSamples {
            if sample.value.isFinite, sample.value > 0 {
                result.append(MetricSample(timestamp: sample.timestamp, value: 3600.0 / sample.value))
            }
        }
        return result
    }

    /// Allure s/km depuis la vitesse m/s (a = 1000 / v) ; vitesses non positives écartées.
    public static func convert_speed_to_pace_sec_per_km(_ speedSamplesMs: [MetricSample]) -> [MetricSample] {
        var result: [MetricSample] = []
        for sample in speedSamplesMs {
            if sample.value.isFinite, sample.value > 0 {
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
