import Foundation

/// Zone cardiaque nominale avec borne supérieure inclusive en bpm.
public struct HeartRateZone: Codable, Hashable, Sendable {
    /// Index de la zone, de 1 (la plus basse) à 5 (la plus haute).
    public let index: Int
    public let name: String
    /// Borne supérieure de la zone en bpm (valeur incluse), modifiable dans les réglages.
    public var upperBoundBpm: Double

    public init(index: Int, name: String, upperBoundBpm: Double) {
        self.index = index
        self.name = name
        self.upperBoundBpm = upperBoundBpm
    }
}

/// Ensemble des cinq zones cardiaques configurables depuis l'application iOS.
/// Aucune formule de calcul n'est imposée : les bornes sont saisies par l'utilisateur.
public struct HeartRateZones: Codable, Hashable, Sendable {
    /// Les cinq zones, triées par borne croissante.
    public var zones: [HeartRateZone]

    public init(zones: [HeartRateZone]) {
        self.zones = zones
    }

    /// Bornes génériques par défaut, entièrement modifiables dans les réglages iOS.
    public static var defaults: HeartRateZones {
        HeartRateZones(zones: [
            HeartRateZone(index: 1, name: "Récupération", upperBoundBpm: 120),
            HeartRateZone(index: 2, name: "Endurance", upperBoundBpm: 140),
            HeartRateZone(index: 3, name: "Aérobie", upperBoundBpm: 158),
            HeartRateZone(index: 4, name: "Seuil", upperBoundBpm: 172),
            HeartRateZone(index: 5, name: "Maximal", upperBoundBpm: 220)
        ])
    }

    /// Estimation de la FC max avec la formule utilisée par les apps Santé/Fitness d'Apple :
    /// 208 − 0,7 × âge sous 40 ans, 208 − 0,9 × âge à partir de 40 ans.
    public static func estimated_max_heart_rate_bpm(age_years: Int) -> Double {
        var coefficient: Double
        if age_years < 40 {
            coefficient = 0.7
        } else {
            coefficient = 0.9
        }
        return 208.0 - coefficient * Double(age_years)
    }

    /// Les cinq zones calculées depuis une FC max : bornes à 60 / 70 / 80 / 90 / 100 %.
    public static func calculated_zones(max_heart_rate_bpm: Double) -> HeartRateZones {
        let fractions = [0.6, 0.7, 0.8, 0.9, 1.0]
        let names = ["Récupération", "Endurance", "Aérobie", "Seuil", "Maximal"]
        var zones: [HeartRateZone] = []
        for (offset, fraction) in fractions.enumerated() {
            let bound = (max_heart_rate_bpm * fraction).rounded()
            zones.append(HeartRateZone(index: offset + 1, name: names[offset], upperBoundBpm: bound))
        }
        return HeartRateZones(zones: zones)
    }

    /// Les cinq zones calculées depuis un âge (formule Apple ci-dessus).
    public static func calculated_zones(age_years: Int) -> HeartRateZones {
        let maxHr = estimated_max_heart_rate_bpm(age_years: age_years)
        return calculated_zones(max_heart_rate_bpm: maxHr)
    }

    /// Index de la zone correspondant à une fréquence cardiaque donnée.
    /// Sous la première borne : zone 1. Au-dessus de la dernière : zone la plus haute.
    public func zone_index(for_bpm bpm: Double) -> Int {
        var result = zones.last?.index ?? 1
        for zone in zones {
            if bpm <= zone.upperBoundBpm {
                result = zone.index
                break
            }
        }
        return result
    }

    /// Nom de la zone pour une fréquence cardiaque donnée.
    public func zone_name(for_bpm bpm: Double) -> String {
        let index = zone_index(for_bpm: bpm)
        for zone in zones {
            if zone.index == index {
                return zone.name
            }
        }
        return "Zone \(index)"
    }
}
