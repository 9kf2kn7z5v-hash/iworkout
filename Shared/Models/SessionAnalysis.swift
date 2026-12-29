import Foundation
import CryptoKit

/// Analyse post-séance, stockée en fichier annexe (`<id>.analysis.json`) à côté de la séance.
/// Versionnée : chaque rapport porte sa version de formule ; le recalcul est manuel et ne
/// modifie jamais les données brutes de la séance.
/// v2 : série de distance effective + provenance (dérivation GPS pour les séances pré-v2).
/// v3 (IW-UI-01-C02) : dénivelé avec provenance HealthKit/GPS, nuit précédente dans la
/// récupération, stades bruts et séries nocturnes pour l'hypnogramme. Les sidecars v1/v2
/// sont invalidés par version et recalculés au premier accès (sans doublon de séance).
/// v4 (IW-UI-01-C04) : temps standards élargis (mile, 3 km) plafonnés à la distance
/// totale HealthKit ; cadence fenêtrée portée par la série de graphique. Le sidecar porte
/// une empreinte de la séance source : toute modification de la séance (re-seed démo,
/// enrichissement d'une séance importée) invalide le sidecar au premier accès.
public struct SessionAnalysis: Codable, Hashable, Sendable {
    /// v12 : empreinte calculée sur les valeurs brutes, sans encoder toute la séance.
    /// v14 : pentes lissées sur 60 m, moyennes des kilomètres pondérées par le temps.
    public static let currentVersion = 15

    public let sessionId: UUID
    public var version: Int
    public var computedAt: Date
    /// Splits kilométriques (interpolation exacte des franchissements).
    public var kilometerSplits: [SessionSplit]
    public var halfKilometerSplits: [SessionSplit]
    public var hundredMeterSplits: [SessionSplit]
    /// Segments entre événements de pause/reprise.
    public var activeBlockSplits: [SessionSplit]
    public var performance: SessionRecords.Report?
    public var drift: HRDriftCalculator.Report?
    public var trimp: TrimpCalculator.Report?
    public var strides: StrideAnalyzer.Report?
    public var elevation: ElevationAnalyzer.Report?
    public var wind: WindReport?
    public var dataQuality: DataQualityReport?
    /// Récupération (nuit suivante) : remplie côté iPhone après synchronisation.
    public var recovery: RecoveryReport?
    /// Mesures cardiaques HealthKit des deux minutes suivant la séance.
    public var postWorkoutHeartRate: [MetricSample]?
    /// Série de distance effective (enregistrée ou dérivée du tracé GPS).
    public var distanceSamples: [MetricSample]
    /// Provenance de `distanceSamples` (jamais une estimation silencieuse).
    public var distanceSeriesSource: DistanceSeriesSource
    /// Empreinte (SHA-256) de la séance source au calcul : un sidecar dont
    /// l'empreinte ne correspond plus à la séance est recalculé au premier accès.
    public var sourceFingerprint: String?
    public var parameters: SessionAnalysisCalculator.Parameters? = nil

    public init(sessionId: UUID) {
        self.sessionId = sessionId
        self.version = Self.currentVersion
        self.computedAt = Date()
        self.kilometerSplits = []
        self.halfKilometerSplits = []
        self.hundredMeterSplits = []
        self.activeBlockSplits = []
        self.performance = nil
        self.drift = nil
        self.trimp = nil
        self.strides = nil
        self.elevation = nil
        self.wind = nil
        self.dataQuality = nil
        self.recovery = nil
        self.postWorkoutHeartRate = nil
        self.distanceSamples = []
        self.distanceSeriesSource = .none
        self.sourceFingerprint = nil
    }

    /// Empreinte de la séance : SHA-256 des agrégats et des valeurs brutes de chaque série.
    /// Les séries sont lues en octets : plusieurs heures de mesures prennent quelques
    /// millisecondes, là où leur encodage JSON prenait autant de temps que l'analyse.
    public static func fingerprint(of session: RunningSession) -> String {
        var hasher = SHA256()
        var header = session
        header.clear_series()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(header) { hasher.update(data: data) }
        func add(_ data: Data) {
            withUnsafeBytes(of: data.count) { hasher.update(bufferPointer: $0) }
            hasher.update(data: data)
        }
        for series in [session.heartRateSamples, session.powerSamples, session.cadenceSamples, session.paceSamples,
                       session.distanceSamples, session.stepCountSamples, session.strideLengthSamples,
                       session.groundContactTimeMsSamples, session.verticalOscillationCmSamples, session.runningSpeedSamples] {
            add(PackedSeries.pack(series))
        }
        add(PackedSeries.pack(session.gpsPoints))
        add(PackedSeries.pack(session.activeEnergyIntervals ?? []))
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Vrai si l'analyse a été calculée sur l'état actuel de la séance source ;
    /// un sidecar sans empreinte (version antérieure) n'est jamais à jour.
    public func is_current(for session: RunningSession) -> Bool {
        var result = false
        if let fingerprint = sourceFingerprint {
            result = version == Self.currentVersion && fingerprint == Self.fingerprint(of: session)
        }
        return result
    }

    /// Décodage rétrocompatible : les sidecars v1 (sans série de distance) reçoivent
    /// les valeurs par défaut ; l'invalidation par version déclenche alors un recalcul.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.sessionId = try container.decode(UUID.self, forKey: .sessionId)
        self.version = try container.decode(Int.self, forKey: .version)
        self.computedAt = try container.decode(Date.self, forKey: .computedAt)
        self.kilometerSplits = try container.decode([SessionSplit].self, forKey: .kilometerSplits)
        self.halfKilometerSplits = try container.decode([SessionSplit].self, forKey: .halfKilometerSplits)
        self.hundredMeterSplits = try container.decode([SessionSplit].self, forKey: .hundredMeterSplits)
        self.activeBlockSplits = try container.decode([SessionSplit].self, forKey: .activeBlockSplits)
        self.performance = try container.decodeIfPresent(SessionRecords.Report.self, forKey: .performance)
        self.drift = try container.decodeIfPresent(HRDriftCalculator.Report.self, forKey: .drift)
        self.trimp = try container.decodeIfPresent(TrimpCalculator.Report.self, forKey: .trimp)
        self.strides = try container.decodeIfPresent(StrideAnalyzer.Report.self, forKey: .strides)
        self.elevation = try container.decodeIfPresent(ElevationAnalyzer.Report.self, forKey: .elevation)
        self.wind = try container.decodeIfPresent(WindReport.self, forKey: .wind)
        self.dataQuality = try container.decodeIfPresent(DataQualityReport.self, forKey: .dataQuality)
        self.recovery = try container.decodeIfPresent(RecoveryReport.self, forKey: .recovery)
        self.postWorkoutHeartRate = try container.decodeIfPresent([MetricSample].self, forKey: .postWorkoutHeartRate)
        self.distanceSamples = try container.decodeIfPresent([MetricSample].self, forKey: .distanceSamples) ?? []
        self.distanceSeriesSource = try container.decodeIfPresent(DistanceSeriesSource.self, forKey: .distanceSeriesSource) ?? .none
        self.parameters = try container.decodeIfPresent(SessionAnalysisCalculator.Parameters.self, forKey: .parameters)
        self.sourceFingerprint = try container.decodeIfPresent(String.self, forKey: .sourceFingerprint)
    }
}

/// Vent relatif calculé par observation météo de la séance.
public struct WindSample: Codable, Hashable, Sendable {
    public let timestamp: Date
    public let windSpeedMs: Double
    /// Direction de provenance météorologique (degrés).
    public let windFromDegrees: Double
    /// Cap du coureur au moment de l'observation (nil si pas de tracé exploitable).
    public let runnerHeadingDegrees: Double?
    /// Composante longitudinale (m/s, > 0 favorable).
    public let alongMs: Double?
    /// Composante latérale (m/s, > 0 pousse à droite).
    public let crossMs: Double?
    public let label: String

    public init(
        timestamp: Date,
        windSpeedMs: Double,
        windFromDegrees: Double,
        runnerHeadingDegrees: Double?,
        alongMs: Double?,
        crossMs: Double?,
        label: String
    ) {
        self.timestamp = timestamp
        self.windSpeedMs = windSpeedMs
        self.windFromDegrees = windFromDegrees
        self.runnerHeadingDegrees = runnerHeadingDegrees
        self.alongMs = alongMs
        self.crossMs = crossMs
        self.label = label
    }
}

/// Rapport de vent relatif sur la séance (une entrée par observation météo).
public struct WindReport: Codable, Hashable, Sendable {
    public let samples: [WindSample]
    public let trace: MetricTrace

    public init(samples: [WindSample], trace: MetricTrace) {
        self.samples = samples
        self.trace = trace
    }
}

/// Qualité d'une métrique spécifique (source, couverture, fiabilité, note).
public struct MetricQuality: Codable, Hashable, Sendable {
    public let metricName: String
    public let source: MetricSource
    public let sampleCount: Int
    public let coveredSeconds: Double?
    public let reliability: MetricReliability
    public let note: String?

    public init(metricName: String, source: MetricSource, sampleCount: Int, coveredSeconds: Double?, reliability: MetricReliability, note: String?) {
        self.metricName = metricName
        self.source = source
        self.sampleCount = sampleCount
        self.coveredSeconds = coveredSeconds
        self.reliability = reliability
        self.note = note
    }
}

/// Rapport de qualité global de la séance (par métrique + compteurs GPS).
public struct DataQualityReport: Codable, Hashable, Sendable {
    public let metrics: [MetricQuality]
    public let gpsRejectedCount: Int
    public let gpsGapCount: Int
    /// Écart en mètres entre la distance système et la longueur du tracé GPS accepté.
    public let gpsTrackDeltaMeters: Double?

    public init(metrics: [MetricQuality], gpsRejectedCount: Int, gpsGapCount: Int, gpsTrackDeltaMeters: Double?) {
        self.metrics = metrics
        self.gpsRejectedCount = gpsRejectedCount
        self.gpsGapCount = gpsGapCount
        self.gpsTrackDeltaMeters = gpsTrackDeltaMeters
    }
}

/// Détail complet d'une nuit pour l'affichage (IW-UI-01-C02) : résumé, segments
/// bruts (hypnogramme sur vrais intervalles), réveils et séries nocturnes décimées.
public struct NightDetail: Codable, Hashable, Sendable {
    public let report: SleepRecoveryMath.NightReport
    /// Segments de sommeil rognés à l'épisode (stades réels, jamais inventés).
    public let segments: [SleepRecoveryMath.SleepSegment]
    /// Nombre de réveils et durée cumulée (stade « éveillé »).
    public let wakeCount: Int
    public let wakeTotalSeconds: Double
    /// Séries nocturnes décimées (graphiques min/max/moyenne ; vides si non mesurés).
    public let heartRateSamples: [MetricSample]
    public let hrvSdnnSamples: [MetricSample]
    public let respiratoryRateSamples: [MetricSample]
    public let spo2Samples: [MetricSample]
    /// Saturation de 0 à 100. Les nuits enregistrées avant le 26 décembre 2026 la gardaient de 0 à 1.
    public var oxygenSamples: [MetricSample] {
        spo2Samples.map { $0.value <= 1 ? MetricSample(timestamp: $0.timestamp, value: $0.value * 100) : $0 }
    }
    public let wristTemperatureCelsiusSamples: [MetricSample]

    public init(
        report: SleepRecoveryMath.NightReport,
        segments: [SleepRecoveryMath.SleepSegment],
        wakeCount: Int,
        wakeTotalSeconds: Double,
        heartRateSamples: [MetricSample],
        hrvSdnnSamples: [MetricSample],
        respiratoryRateSamples: [MetricSample],
        spo2Samples: [MetricSample],
        wristTemperatureCelsiusSamples: [MetricSample]
    ) {
        self.report = report
        self.segments = segments
        self.wakeCount = wakeCount
        self.wakeTotalSeconds = wakeTotalSeconds
        self.heartRateSamples = heartRateSamples
        self.hrvSdnnSamples = hrvSdnnSamples
        self.respiratoryRateSamples = respiratoryRateSamples
        self.spo2Samples = spo2Samples
        self.wristTemperatureCelsiusSamples = wristTemperatureCelsiusSamples
    }
}

/// Récupération après séance : nuit sélectionnée + baselines habituelles.
/// Les valeurs sont des TENDANCES (stress, alcool, maladie, chaleur influencent ces mesures),
/// jamais un diagnostic.
public struct RecoveryReport: Codable, Hashable, Sendable {
    /// Nuit principale associée à la séance (nil si aucun épisode significatif trouvé).
    public let night: SleepRecoveryMath.NightReport?
    /// Autres nuits consultables dans la fenêtre de recherche.
    public let otherNights: [SleepRecoveryMath.Episode]
    /// FC nocturne moyenne des 7 / 28 nuits précédentes (baseline).
    public let baselineHR7DaysBpm: Double?
    public let baselineHR28DaysBpm: Double?
    /// Écart relatif de la FC nocturne à la baseline, en %.
    public let hrDeviation7DaysPercent: Double?
    public let hrDeviation28DaysPercent: Double?
    /// HRV SDNN moyenne des 7 nuits précédentes (ms) et écart relatif en %.
    public let baselineHRV7DaysMs: Double?
    public let hrvDeviation7DaysPercent: Double?
    public let computedAt: Date
    /// Détail complet de la nuit suivante (hypnogramme + séries nocturnes, IW-UI-01-C02).
    public let nightDetail: NightDetail?
    /// Détail complet de la nuit précédente à la séance (IW-UI-01-C02).
    public let previousNightDetail: NightDetail?

    public init(
        night: SleepRecoveryMath.NightReport?,
        otherNights: [SleepRecoveryMath.Episode],
        baselineHR7DaysBpm: Double?,
        baselineHR28DaysBpm: Double?,
        hrDeviation7DaysPercent: Double?,
        hrDeviation28DaysPercent: Double?,
        baselineHRV7DaysMs: Double?,
        hrvDeviation7DaysPercent: Double?,
        computedAt: Date,
        nightDetail: NightDetail? = nil,
        previousNightDetail: NightDetail? = nil
    ) {
        self.night = night
        self.otherNights = otherNights
        self.baselineHR7DaysBpm = baselineHR7DaysBpm
        self.baselineHR28DaysBpm = baselineHR28DaysBpm
        self.hrDeviation7DaysPercent = hrDeviation7DaysPercent
        self.hrDeviation28DaysPercent = hrDeviation28DaysPercent
        self.baselineHRV7DaysMs = baselineHRV7DaysMs
        self.hrvDeviation7DaysPercent = hrvDeviation7DaysPercent
        self.computedAt = computedAt
        self.nightDetail = nightDetail
        self.previousNightDetail = previousNightDetail
    }

    /// Décodage rétrocompatible : les rapports antérieurs à C02 n'ont pas de détails
    /// de nuits (hypnogramme/séries) ; les champs restent nil sans casser le sidecar.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.night = try container.decodeIfPresent(SleepRecoveryMath.NightReport.self, forKey: .night)
        self.otherNights = try container.decodeIfPresent([SleepRecoveryMath.Episode].self, forKey: .otherNights) ?? []
        self.baselineHR7DaysBpm = try container.decodeIfPresent(Double.self, forKey: .baselineHR7DaysBpm)
        self.baselineHR28DaysBpm = try container.decodeIfPresent(Double.self, forKey: .baselineHR28DaysBpm)
        self.hrDeviation7DaysPercent = try container.decodeIfPresent(Double.self, forKey: .hrDeviation7DaysPercent)
        self.hrDeviation28DaysPercent = try container.decodeIfPresent(Double.self, forKey: .hrDeviation28DaysPercent)
        self.baselineHRV7DaysMs = try container.decodeIfPresent(Double.self, forKey: .baselineHRV7DaysMs)
        self.hrvDeviation7DaysPercent = try container.decodeIfPresent(Double.self, forKey: .hrvDeviation7DaysPercent)
        self.computedAt = try container.decode(Date.self, forKey: .computedAt)
        self.nightDetail = try container.decodeIfPresent(NightDetail.self, forKey: .nightDetail)
        self.previousNightDetail = try container.decodeIfPresent(NightDetail.self, forKey: .previousNightDetail)
    }
}
