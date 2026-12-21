import Foundation

/// Analyse du profil altimétrique d'un tracé GPS.
///
/// Méthode documentée :
/// - Le dénivelé positif/négatif n'est PAS la somme brute des variations GPS :
///   un deadband de 2 m est appliqué (algorithme à référence glissante) pour écarter
///   le bruit altimétrique typique du GPS de poche.
/// - La pente par tronçon = Δaltitude / distance horizontale ; les seuils de
///   « montée » (+2 %) et « descente » (−2 %) sont documentés ci-dessous.
public enum ElevationAnalyzer {

    /// v3 : précision verticale et découpage des portions valides. v2 (IW-UI-01-C02) : priorité aux métadonnées HealthKit de l'activité
    /// (HKMetadataKeyElevationAscended / Descended) pour le dénivelé ; le calcul
    /// GPS n'est plus qu'un repli documenté. Jamais l'inverse.
    public static let formulaVersion = 3

    /// Deadband anti-bruit en mètres (même valeur que les splits, cohérence).
    public static let deadbandMeters = 2.0
    /// Seuil de pente (fraction) au-delà duquel un tronçon est « en montée ».
    public static let uphillSlopeThreshold = 0.02
    /// Seuil de pente (fraction) en dessous duquel un tronçon est « en descente ».
    public static let downhillSlopeThreshold = -0.02

    /// Point du profil altimétrique (distance cumulée sur le tracé, altitude).
    public struct ProfilePoint: Codable, Hashable, Sendable {
        public let distanceAlongTrackM: Double
        public let elevationM: Double

        public init(distanceAlongTrackM: Double, elevationM: Double) {
            self.distanceAlongTrackM = distanceAlongTrackM
            self.elevationM = elevationM
        }
    }

    /// Rapport de dénivelé.
    public struct Report: Codable, Hashable, Sendable {
        public let minElevationM: Double?
        public let maxElevationM: Double?
        public let startElevationM: Double?
        public let endElevationM: Double?
        public let positiveElevationM: Double
        public let negativeElevationM: Double
        public let positiveElevationAvailable: Bool?
        public let negativeElevationAvailable: Bool?
        /// Provenance du dénivelé positif/négatif : HealthKit (métadonnées de
        /// l'activité) ou CoreLocation (calcul GPS, repli documenté).
        public let elevationSource: MetricSource
        /// Dénivelé net = fin − départ.
        public let netElevationM: Double?
        /// Pente moyenne du parcours (fraction, ex. 0.03 = 3 %), nil si distance nulle.
        public let meanSlope: Double?
        /// Plus forte pente de montée observée (fraction).
        public let maxUphillSlope: Double?
        /// Plus forte pente de descente observée (fraction, négative).
        public let maxDownhillSlope: Double?
        /// Distance parcourue en montée / descente / plat (mètres).
        public let uphillDistanceM: Double
        public let downhillDistanceM: Double
        public let flatDistanceM: Double
        /// Profil décimé pour le graphique (les données brutes restent dans la séance).
        public let profile: [ProfilePoint]
        public let trace: MetricTrace

        public init(
            minElevationM: Double?,
            maxElevationM: Double?,
            startElevationM: Double?,
            endElevationM: Double?,
            positiveElevationM: Double,
            negativeElevationM: Double,
            elevationSource: MetricSource,
            netElevationM: Double?,
            meanSlope: Double?,
            maxUphillSlope: Double?,
            maxDownhillSlope: Double?,
            uphillDistanceM: Double,
            downhillDistanceM: Double,
            flatDistanceM: Double,
            profile: [ProfilePoint],
            trace: MetricTrace,
            positiveElevationAvailable: Bool? = nil,
            negativeElevationAvailable: Bool? = nil
        ) {
            self.minElevationM = minElevationM
            self.maxElevationM = maxElevationM
            self.startElevationM = startElevationM
            self.endElevationM = endElevationM
            self.positiveElevationM = positiveElevationM
            self.negativeElevationM = negativeElevationM
            self.positiveElevationAvailable = positiveElevationAvailable
            self.negativeElevationAvailable = negativeElevationAvailable
            self.elevationSource = elevationSource
            self.netElevationM = netElevationM
            self.meanSlope = meanSlope
            self.maxUphillSlope = maxUphillSlope
            self.maxDownhillSlope = maxDownhillSlope
            self.uphillDistanceM = uphillDistanceM
            self.downhillDistanceM = downhillDistanceM
            self.flatDistanceM = flatDistanceM
            self.profile = profile
            self.trace = trace
        }
    }

    /// Calcule le rapport depuis les points GPS acceptés (vide → rapport à zéro et nil).
    /// Priorité documentée (IW-UI-01-C02) : si les métadonnées HealthKit de
    /// l'activité portent un dénivelé ascendant/descendant, celui-ci est utilisé
    /// tel quel (source plus fiable) ; le calcul GPS n'est alors plus qu'un repli.
    /// Le profil, les altitudes min/max et les pentes restent toujours issues du tracé.
    public static func compute(
        points rawPoints: [GPSSample],
        hkAscendedMeters: Double? = nil,
        hkDescendedMeters: Double? = nil
    ) -> Report {
        let points = TrackSeries.normalized_points(rawPoints)
        let validAltitudes = points.filter(\.hasValidAltitude).map(\.altitude)
        let hasValidPair = zip(points, points.dropFirst()).contains { $0.0.hasValidAltitude && $0.1.hasValidAltitude }
        var minElevation: Double?
        var maxElevation: Double?
        var startElevation: Double?
        var endElevation: Double?
        var positive = 0.0
        var negative = 0.0
        var net: Double?
        var meanSlope: Double?
        var maxUphill: Double?
        var maxDownhill: Double?
        var uphillDistance = 0.0
        var downhillDistance = 0.0
        var flatDistance = 0.0
        var profile: [ProfilePoint] = []
        if points.count >= 2 {
            minElevation = validAltitudes.min()
            maxElevation = validAltitudes.max()
            if let first = points.first, first.hasValidAltitude { startElevation = first.altitude }
            if let last = points.last, last.hasValidAltitude { endElevation = last.altitude }
            if let startElevation, let endElevation { net = endElevation - startElevation }
            // Distance horizontale cumulée (Haversine entre points consécutifs).
            var cumulative: [Double] = [0]
            for index in 1..<points.count {
                let previous = points[index - 1]
                let current = points[index]
                let segment = RunningMath.haversine_meters(
                    from_lat: previous.latitude,
                    from_lon: previous.longitude,
                    to_lat: current.latitude,
                    to_lon: current.longitude
                )
                cumulative.append(cumulative.last! + segment)
            }
            let totalHorizontal = cumulative.last!
            // Dénivelé avec deadband à référence glissante.
            var reference: Double?
            for point in points {
                guard point.hasValidAltitude else { reference = nil; continue }
                if let previous = reference {
                    if point.altitude > previous + Self.deadbandMeters {
                        positive += point.altitude - previous
                        reference = point.altitude
                    } else if point.altitude < previous - Self.deadbandMeters {
                        negative += previous - point.altitude
                        reference = point.altitude
                    }
                } else {
                    reference = point.altitude
                }
            }
            // Pentes par tronçon + distances catégorisées.
            for index in 1..<points.count {
                let horizontalDelta = cumulative[index] - cumulative[index - 1]
                if horizontalDelta > 1, points[index].hasValidAltitude, points[index - 1].hasValidAltitude {
                    let slope = (points[index].altitude - points[index - 1].altitude) / horizontalDelta
                    if slope > Self.uphillSlopeThreshold {
                        uphillDistance += horizontalDelta
                        if maxUphill == nil || slope > maxUphill! {
                            maxUphill = slope
                        }
                    } else if slope < Self.downhillSlopeThreshold {
                        downhillDistance += horizontalDelta
                        if maxDownhill == nil || slope < maxDownhill! {
                            maxDownhill = slope
                        }
                    } else {
                        flatDistance += horizontalDelta
                    }
                }
            }
            if totalHorizontal > 0, validAltitudes.count == points.count, let net {
                meanSlope = net / totalHorizontal
            }
            let validProfile = points.indices.compactMap { index -> ProfilePoint? in
                guard points[index].hasValidAltitude else { return nil }
                return ProfilePoint(distanceAlongTrackM: cumulative[index], elevationM: points[index].altitude)
            }
            profile = downsampled_profile(validProfile, targetCount: 200)
        }
        // Priorité aux métadonnées HealthKit : un dénivelé déclaré par la source
        /// n'est JAMAIS remplacé par l'estimation GPS (moins fiable).
        let ascended = hkAscendedMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let descended = hkDescendedMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        var elevationSource: MetricSource = hasValidPair ? .coreLocation : .unavailable
        var limitations = "Altitude GPS : estimation, deadband \(Int(Self.deadbandMeters)) m. Les tronçons sans altitude valide ne sont pas classés."
        if let ascended { positive = ascended }
        if let descended { negative = descended }
        if ascended != nil || descended != nil {
            if ascended != nil && descended != nil {
                elevationSource = .healthKit
                limitations = "Dénivelé HealthKit ; profil, altitudes et pentes depuis les mesures GPS valides."
            } else {
                elevationSource = .calculated
                limitations = "Dénivelé mixte : métadonnée HealthKit disponible, autre sens estimé uniquement si le GPS est valide."
            }
        }
        let reliability: MetricReliability
        if ascended != nil && descended != nil {
            reliability = .high
        } else if hasValidPair {
            reliability = .medium
        } else if ascended != nil || descended != nil {
            reliability = .low
        } else {
            reliability = .none
        }
        let trace = MetricTrace(
            source: elevationSource,
            reliability: reliability,
            sampleCount: validAltitudes.count,
            coveredSeconds: nil,
            formulaVersion: Self.formulaVersion,
            limitations: limitations
        )
        return Report(
            minElevationM: minElevation,
            maxElevationM: maxElevation,
            startElevationM: startElevation,
            endElevationM: endElevation,
            positiveElevationM: positive,
            negativeElevationM: negative,
            elevationSource: elevationSource,
            netElevationM: net,
            meanSlope: meanSlope,
            maxUphillSlope: maxUphill,
            maxDownhillSlope: maxDownhill,
            uphillDistanceM: uphillDistance,
            downhillDistanceM: downhillDistance,
            flatDistanceM: flatDistance,
            profile: profile,
            trace: trace,
            positiveElevationAvailable: ascended != nil || hasValidPair,
            negativeElevationAvailable: descended != nil || hasValidPair
        )
    }

    /// Décimation du profil pour l'affichage (au plus `targetCount` points),
    /// sans altérer les données brutes conservées dans la séance.
    private static func downsampled_profile(_ points: [ProfilePoint], targetCount: Int) -> [ProfilePoint] {
        guard targetCount > 1, points.count > targetCount else { return points }
        return (0..<targetCount).map { index in
            points[Int(Double(index) * Double(points.count - 1) / Double(targetCount - 1))]
        }
    }
}
