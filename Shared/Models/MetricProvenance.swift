import Foundation

/// Provenance d'une valeur : d'où vient réellement la donnée affichée.
/// Aucune estimation n'est jamais présentée comme une mesure réelle.
public enum MetricSource: String, Codable, CaseIterable, Sendable {
    /// Capteur ou système ayant produit la mesure directement.
    case measured
    /// Fournie par HealthKit (capteur Apple Watch ou autre source Santé).
    case healthKit
    /// Fournie par WeatherKit (observation fournisseur, pas une mesure locale).
    case weatherKit
    /// Fournie par CoreLocation (GPS).
    case coreLocation
    /// Calculée depuis des données brutes enregistrées (formule documentée).
    case calculated
    /// Estimation : modèle approbatif, toujours étiqueté comme tel.
    case estimated
    /// Donnée non disponible sur cette séance.
    case unavailable

    public var label: String {
        switch self {
        case .measured:
            return tr("Mesurée")
        case .healthKit:
            return "HealthKit"
        case .weatherKit:
            return "WeatherKit"
        case .coreLocation:
            return "CoreLocation"
        case .calculated:
            return tr("Calculée")
        case .estimated:
            return tr("Estimée")
        case .unavailable:
            return tr("Indisponible")
        }
    }
}

/// Niveau de fiabilité d'une métrique, seuils documentés dans le calculateur qui l'émet.
public enum MetricReliability: Int, Codable, CaseIterable, Sendable {
    case high = 3
    case medium = 2
    case low = 1
    case none = 0

    public var label: String {
        switch self {
        case .high:
            return tr("Fiable")
        case .medium:
            return tr("Moyenne")
        case .low:
            return tr("Faible")
        case .none:
            return tr("Insuffisante")
        }
    }
}

/// En-tête de traçabilité commun à tous les rapports d'analyse.
/// Identifie la méthode, sa version et les données effectivement utilisées.
public struct MetricTrace: Codable, Hashable, Sendable {
    public let source: MetricSource
    public let reliability: MetricReliability
    /// Nombre d'échantillons entrant dans le calcul.
    public let sampleCount: Int
    /// Durée couverte par les échantillons, en secondes.
    public let coveredSeconds: TimeInterval?
    /// Version de la formule utilisée (incrémentée si la définition change).
    public let formulaVersion: Int
    /// Limitations connues du calcul (texte court, affiché tel quel).
    public let limitations: String?

    public init(
        source: MetricSource,
        reliability: MetricReliability,
        sampleCount: Int,
        coveredSeconds: TimeInterval? = nil,
        formulaVersion: Int,
        limitations: String? = nil
    ) {
        self.source = source
        self.reliability = reliability
        self.sampleCount = sampleCount
        self.coveredSeconds = coveredSeconds
        self.formulaVersion = formulaVersion
        self.limitations = limitations
    }
}
