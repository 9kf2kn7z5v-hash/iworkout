import Foundation

/// Niveau de qualité GPS, seuils documentés dans `GPSQualityAssessor`.
public enum GPSQualityLevel: Int, Codable, CaseIterable, Sendable {
    case excellent
    case good
    case fair
    case poor

    public var label: String {
        switch self {
        case .excellent:
            return tr("Excellente")
        case .good:
            return tr("Bonne")
        case .fair:
            return tr("Moyenne")
        case .poor:
            return tr("Faible")
        }
    }
}

/// Rapport de qualité du suivi GPS d'une séance.
/// La précision moyenne/mediane décrit la fiabilité des positions, pas la précision réelle du parcours.
public struct GPSQualityReport: Codable, Hashable, Sendable {
    public let validPointCount: Int
    public let rejectedPointCount: Int
    /// Moyenne des horizontalAccuracy des points valides, en mètres.
    public let meanAccuracy: Double?
    /// Médiane des horizontalAccuracy des points valides, en mètres.
    public let medianAccuracy: Double?
    /// Pire (maximale) horizontalAccuracy observée, en mètres.
    public let worstAccuracy: Double?
    public let interruptionCount: Int
    /// Plus longue coupure GPS en secondes, si au moins une coupure.
    public let longestGapSeconds: TimeInterval?
    public let level: GPSQualityLevel

    public init(
        validPointCount: Int,
        rejectedPointCount: Int,
        meanAccuracy: Double?,
        medianAccuracy: Double?,
        worstAccuracy: Double?,
        interruptionCount: Int,
        longestGapSeconds: TimeInterval?,
        level: GPSQualityLevel
    ) {
        self.validPointCount = validPointCount
        self.rejectedPointCount = rejectedPointCount
        self.meanAccuracy = meanAccuracy
        self.medianAccuracy = medianAccuracy
        self.worstAccuracy = worstAccuracy
        self.interruptionCount = interruptionCount
        self.longestGapSeconds = longestGapSeconds
        self.level = level
    }
}
