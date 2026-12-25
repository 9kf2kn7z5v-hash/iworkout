import Foundation

/// Orchestrateur de l'analyse post-séance : assemble tous les calculateurs purs
/// en un `SessionAnalysis` versionné. Fonction totale sur les données brutes de la séance ;
/// aucune donnée n'est inventée, chaque rapport porte sa trace de provenance.
public enum SessionAnalysisCalculator {

    /// Paramètres nécessaires au calcul (issus des réglages utilisateur).
    public struct Parameters: Sendable, Hashable, Codable {
        public let restingHeartRateBpm: Double
        public let maxHeartRateBpm: Double
        public let trimpGender: TrimpCalculator.Gender

        public init(restingHeartRateBpm: Double, maxHeartRateBpm: Double, trimpGender: TrimpCalculator.Gender) {
            self.restingHeartRateBpm = restingHeartRateBpm
            self.maxHeartRateBpm = maxHeartRateBpm
            self.trimpGender = trimpGender
        }
    }

    /// Calcule l'analyse complète d'une séance (hors récupération, gérée côté iPhone).
    public static func compute(session: RunningSession, parameters: Parameters) -> SessionAnalysis {
        var analysis = SessionAnalysis(sessionId: session.id)
        analysis.parameters = parameters
        analysis.sourceFingerprint = SessionAnalysis.fingerprint(of: session)
        // Série de distance effective : enregistrée, ou dérivée du tracé GPS pour les
        // séances antérieures au schéma v2 (provenance portée par l'analyse).
        let distance = DistanceSeriesResolver.resolve(session)
        analysis.distanceSamples = distance.samples
        analysis.distanceSeriesSource = distance.source
        // Distance totale effective (max série/déclarée) : évite les splits manquants
        /// quand la série HealthKit ou le tracé dépasse la statistique système.
        let effectiveTotal = DistanceSeriesResolver.effective_total_meters(session)
        let splitInput = SplitCalculator.Input(
            startDate: session.startDate,
            endDate: session.endDate,
            pauses: session.pauses,
            distanceSamples: distance.samples,
            stepCountSamples: session.stepCountSamples,
            heartRateSamples: session.heartRateSamples,
            cadenceSamples: SessionChartData.cadence_source_series(session),
            powerSamples: session.powerSamples,
            gpsPoints: session.gpsPoints,
            totalDistanceMeters: effectiveTotal,
            activeDuration: session.activeDuration
        )
        analysis.kilometerSplits = SplitCalculator.compute_kilometer_splits(splitInput)
        analysis.halfKilometerSplits = SplitCalculator.compute_half_kilometer_splits(splitInput)
        analysis.hundredMeterSplits = SplitCalculator.compute_hundred_meter_splits(splitInput)
        analysis.activeBlockSplits = SplitCalculator.compute_active_block_splits(splitInput)

        // Performance : temps standards + meilleur/pire km + variabilité.
        // IW-UI-01-C04 §11 : les temps standards ne dépassent jamais la distance
        /// totale HealthKit (plafond), même si le tracé GPS est légèrement plus long.
        var standardTimeCapMeters = effectiveTotal
        if session.distanceMeters > 0 {
            standardTimeCapMeters = min(effectiveTotal, session.distanceMeters)
        }
        analysis.performance = SessionRecords.compute(
            kilometerSplits: analysis.kilometerSplits,
            distanceSamples: distance.samples,
            totalDistanceMeters: standardTimeCapMeters,
            wholeActivitySeconds: session.endDate.timeIntervalSince(session.startDate)
        )

        // Dérive cardiaque / découplage aérobie.
        let driftInput = HRDriftCalculator.Input(
            startDate: session.startDate,
            endDate: session.endDate,
            pauses: session.pauses,
            heartRateSamples: session.heartRateSamples,
            distanceSamples: distance.samples,
            powerSamples: session.powerSamples,
            activeDuration: session.activeDuration
        )
        analysis.drift = HRDriftCalculator.compute(driftInput)

        // Charge TRIMP (Banister) avec les paramètres configurés.
        let trimpInput = TrimpCalculator.Input(
            heartRateSamples: session.heartRateSamples,
            zones: session.heartRateZones,
            restingHeartRateBpm: parameters.restingHeartRateBpm,
            maxHeartRateBpm: parameters.maxHeartRateBpm,
            gender: parameters.trimpGender,
            activeDuration: session.activeDuration,
            distanceMeters: session.distanceMeters,
            pauses: session.pauses,
            startDate: session.startDate,
            endDate: session.endDate
        )
        analysis.trimp = TrimpCalculator.compute(trimpInput)

        // Foulée : pas, longueurs, relation allure/cadence.
        let strideInput = StrideAnalyzer.Input(
            distanceMeters: session.distanceMeters,
            activeDuration: session.activeDuration,
            cadenceSamples: SessionChartData.cadence_source_series(session),
            stepLengthSamples: session.strideLengthSamples,
            kilometerSplits: analysis.kilometerSplits,
            measuredSteps: session.stepCountSource == .healthKit ? session.totalSteps : nil,
            pauses: session.pauses
        )
        analysis.strides = StrideAnalyzer.compute(strideInput)

        // Dénivelé et profil altimétrique : priorité aux métadonnées HealthKit
        /// de l'activité (jamais remplacées par l'estimation GPS).
        analysis.elevation = ElevationAnalyzer.compute(
            points: session.gpsPoints,
            hkAscendedMeters: session.hkElevationAscendedMeters,
            hkDescendedMeters: session.hkElevationDescendedMeters
        )

        // Vent relatif par observation météo.
        analysis.wind = WindReportCalculator.compute(weather: session.weather, gpsPoints: session.gpsPoints)

        // Qualité des données par métrique.
        analysis.dataQuality = DataQualityCalculator.compute(session: session, analysis: analysis)
        return analysis
    }
}

/// Évalue la qualité de chaque métrique de la séance (source, couverture, fiabilité).
public enum DataQualityCalculator {

    /// Fraction minimale de couverture pour une fiabilité « haute ».
    static let highCoverageFraction = 0.9
    /// Fraction minimale pour une fiabilité « moyenne ».
    static let mediumCoverageFraction = 0.5

    public static func compute(session: RunningSession, analysis: SessionAnalysis) -> DataQualityReport {
        var metrics: [MetricQuality] = []
        metrics.append(metric_coverage("Fréquence cardiaque", samples: session.heartRateSamples, source: .healthKit, session: session))
        metrics.append(metric_coverage("Puissance", samples: session.powerSamples, source: .healthKit, session: session))
        metrics.append(metric_coverage("Cadence", samples: session.cadenceSamples, source: .calculated, session: session))
        metrics.append(metric_coverage("Allure lissée", samples: session.paceSamples, source: .calculated, session: session))
        // Distance cumulée : série enregistrée ou dérivée du tracé GPS (provenance explicite).
        var distanceSource: MetricSource = .healthKit
        if analysis.distanceSeriesSource == .derivedFromGps {
            distanceSource = .calculated
        }
        var distanceMetric = metric_coverage(
            "Distance cumulée",
            samples: analysis.distanceSamples,
            source: distanceSource,
            session: session
        )
        if analysis.distanceSeriesSource == .derivedFromGps {
            distanceMetric = MetricQuality(
                metricName: distanceMetric.metricName,
                source: .calculated,
                sampleCount: distanceMetric.sampleCount,
                coveredSeconds: distanceMetric.coveredSeconds,
                reliability: distanceMetric.reliability,
                note: "Dérivée du tracé GPS accepté (séance enregistrée avant le schéma v2)."
            )
        }
        metrics.append(distanceMetric)
        metrics.append(metric_coverage("Longueur de pas", samples: session.strideLengthSamples, source: .healthKit, session: session))
        let stepSource = session.stepCountSource ?? (session.sourceDevice == HealthWorkoutImporter.sourceDevice ? .healthKit : .estimated)
        metrics.append(metric_coverage("Pas (cumulés)", samples: session.stepCountSamples, source: stepSource, session: session))
        // Météo : observations horodatées, provenance affichée (jamais locales exactes).
        var weatherReliability: MetricReliability = .medium
        var weatherNote = "Observations horodatées, avec ancienneté et provenance affichées."
        if session.weather.isEmpty {
            weatherReliability = .none
            weatherNote = "Aucune observation enregistrée ni archive récupérée."
        } else if let first = session.weather.first {
            weatherNote = "\(first.source.label) ; ancienneté affichée."
        }
        metrics.append(MetricQuality(
            metricName: "Météo",
            source: .weatherKit,
            sampleCount: session.weather.count,
            coveredSeconds: nil,
            reliability: weatherReliability,
            note: weatherNote
        ))
        // Biomécanique avancée : le temps de contact et l'oscillation verticale sont
        /// réellement lisibles dans HealthKit pour certaines séances (IW-UI-01-C02) ;
        /// indisponibilité explicite sinon (jamais inventés).
        if session.groundContactTimeMsSamples.isEmpty {
            metrics.append(metric_unavailable("Temps de contact au sol"))
        } else {
            metrics.append(metric_coverage("Temps de contact au sol", samples: session.groundContactTimeMsSamples, source: .healthKit, session: session))
        }
        if session.verticalOscillationCmSamples.isEmpty {
            metrics.append(metric_unavailable("Oscillation verticale"))
        } else {
            metrics.append(metric_coverage("Oscillation verticale", samples: session.verticalOscillationCmSamples, source: .healthKit, session: session))
        }
        metrics.append(metric_unavailable("Balance gauche/droite"))
        // Écart distance système vs longueur du tracé GPS accepté (contrôle de cohérence).
        var trackDelta: Double?
        if session.gpsPoints.count >= 2 {
            let trackLength = GPSMath.track_length_meters(session.gpsPoints)
            trackDelta = abs(session.distanceMeters - trackLength)
        }
        return DataQualityReport(
            metrics: metrics,
            gpsRejectedCount: session.rejectedPointCount,
            gpsGapCount: session.gpsGaps.count,
            gpsTrackDeltaMeters: trackDelta
        )
    }

    /// Métrique réellement non mesurable (indisponibilité explicite, jamais inventée).
    private static func metric_unavailable(_ name: String) -> MetricQuality {
        MetricQuality(
            metricName: name,
            source: .unavailable,
            sampleCount: 0,
            coveredSeconds: nil,
            reliability: .none,
            note: "Non fournie par la source pour cette séance."
        )
    }

    /// Qualité d'une série temporelle selon sa couverture de la durée active.
    private static func metric_coverage(
        _ name: String,
        samples: [MetricSample],
        source: MetricSource,
        session: RunningSession
    ) -> MetricQuality {
        var reliability: MetricReliability = .none
        var coverage: Double?
        let active = session.activeDuration
        if samples.count > 0 && active > 0 {
            // La cadence fenêtrée peut normalement être espacée de 60 s ; les
            // autres séries instantanées ne couvrent que les intervalles ≤ 30 s.
            let maxGap: TimeInterval = name == "Cadence" ? 90 : 30
            let observed = RunningMath.covered_statistics(samples: samples, start: session.startDate,
                end: session.endDate, pauses: session.pauses, maxGapSeconds: maxGap).coveredSeconds
            let fraction = min(1, observed / active)
            coverage = min(active, observed)
            if fraction >= highCoverageFraction {
                reliability = .high
            } else if fraction >= mediumCoverageFraction {
                reliability = .medium
            } else {
                reliability = .low
            }
        }
        var note: String?
        if reliability == .low {
            note = "Couverture partielle : valeurs moyennes sensibles aux trous de mesure."
        }
        if reliability == .none && samples.count == 0 {
            note = "Aucun échantillon enregistré pendant la séance."
        }
        return MetricQuality(
            metricName: name,
            source: source,
            sampleCount: samples.count,
            coveredSeconds: coverage,
            reliability: reliability,
            note: note
        )
    }
}
