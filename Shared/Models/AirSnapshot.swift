import Foundation

/// Air respiré pendant une séance : indice européen, polluants et pollens.
/// Valeurs d'un modèle régional (Copernicus, par Open-Meteo), pas d'un capteur sur place.
/// Une donnée que le service n'a pas reste absente.
public struct AirSnapshot: Codable, Hashable, Sendable {
    public struct Pollen: Codable, Hashable, Sendable {
        /// Grains par mètre cube à l'heure de la séance.
        public let hour: Double
        /// Moyenne du jour : c'est elle que visent les seuils des allergologues.
        public let dayMean: Double
        public init(hour: Double, dayMean: Double) {
            self.hour = hour
            self.dayMean = dayMean
        }
    }

    public let observedAt: Date
    public let fetchedAt: Date
    public let europeanAQI: Double?
    /// Polluants en µg/m³.
    public let fineParticles: Double?
    public let coarseParticles: Double?
    public let nitrogenDioxide: Double?
    public let ozone: Double?
    private let pollenByName: [String: Pollen]

    public init(observedAt: Date, fetchedAt: Date, europeanAQI: Double?, fineParticles: Double? = nil, coarseParticles: Double? = nil,
                nitrogenDioxide: Double? = nil, ozone: Double? = nil, pollen: [PollenSpecies: Pollen] = [:]) {
        self.observedAt = observedAt
        self.fetchedAt = fetchedAt
        self.europeanAQI = europeanAQI
        self.fineParticles = fineParticles
        self.coarseParticles = coarseParticles
        self.nitrogenDioxide = nitrogenDioxide
        self.ozone = ozone
        pollenByName = Dictionary(uniqueKeysWithValues: pollen.map { ($0.key.rawValue, $0.value) })
    }

    public subscript(_ species: PollenSpecies) -> Pollen? { pollenByName[species.rawValue] }

    public var quality: AirQualityLevel? { europeanAQI.map(AirQualityLevel.init) }
    public var hasPollen: Bool { !pollenByName.isEmpty }
    /// Faux quand le service a répondu sans aucune mesure : la réponse est conservée, rien n'est redemandé.
    public var hasData: Bool { europeanAQI != nil || fineParticles != nil || hasPollen }

    /// Espèces mesurées, de la plus gênante à la moins gênante.
    public var species: [(species: PollenSpecies, pollen: Pollen, level: PollenLevel)] {
        PollenSpecies.allCases
            .compactMap { species in self[species].map { (species, $0, species.level(dayMean: $0.dayMean)) } }
            .sorted { ($0.2, $0.1.dayMean) > ($1.2, $1.1.dayMean) }
    }

    /// Pollen le plus gênant du jour ; nil sans mesure.
    public var worstPollen: (species: PollenSpecies, level: PollenLevel)? { species.first.map { ($0.species, $0.level) } }
}

/// Paliers de l'indice européen de qualité de l'air.
public enum AirQualityLevel: Int, CaseIterable, Sendable {
    case good, fair, moderate, poor, veryPoor, extremelyPoor

    public init(_ index: Double) {
        self = switch index {
        case ..<20: .good
        case ..<40: .fair
        case ..<60: .moderate
        case ..<80: .poor
        case ..<100: .veryPoor
        default: .extremelyPoor
        }
    }

    public var label: String {
        switch self {
        case .good: tr("Bon")
        case .fair: tr("Correct")
        case .moderate: tr("Moyen")
        case .poor: tr("Mauvais")
        case .veryPoor: tr("Très mauvais")
        case .extremelyPoor: tr("Extrêmement mauvais")
        }
    }
}

public enum PollenLevel: Int, Comparable, CaseIterable, Sendable {
    case none, low, moderate, high, veryHigh

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var label: String {
        switch self {
        case .none: tr("Aucun")
        case .low: tr("Faible")
        case .moderate: tr("Modéré")
        case .high: tr("Élevé")
        case .veryHigh: tr("Très élevé")
        }
    }
}

public enum PollenSpecies: String, CaseIterable, Identifiable, Sendable {
    case grass, birch, alder, olive, mugwort, ragweed

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .grass: tr("Graminées")
        case .birch: tr("Bouleau")
        case .alder: tr("Aulne")
        case .olive: tr("Olivier")
        case .mugwort: tr("Armoise")
        case .ragweed: tr("Ambroisie")
        }
    }

    /// Débuts des niveaux modéré, élevé et très élevé, en grains/m³ de moyenne journalière.
    /// Classes de MétéoSuisse. L'olivier n'y figure pas : saison (10) et pic (100) du service
    /// européen Copernicus, sans palier « très élevé ».
    var thresholds: [Double] {
        switch self {
        case .grass: [20, 50, 150]
        case .birch: [11, 70, 300]
        case .alder: [11, 70, 250]
        case .olive: [10, 100]
        case .mugwort: [6, 15, 50]
        case .ragweed: [6, 11, 40]
        }
    }

    public func level(dayMean: Double) -> PollenLevel {
        guard dayMean >= 0.5 else { return .none }
        return PollenLevel(rawValue: 1 + thresholds.filter { dayMean >= $0 }.count) ?? .low
    }
}
