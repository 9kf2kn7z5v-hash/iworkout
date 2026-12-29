import Foundation

/// Analyse du profil altimétrique d'un tracé GPS.
///
/// Méthode documentée :
/// - Le dénivelé positif/négatif n'est PAS la somme brute des variations GPS :
///   un deadband de 2 m est appliqué (algorithme à référence glissante) pour écarter
///   le bruit altimétrique typique du GPS de poche.
/// - La pente se mesure sur des tronçons d'environ 60 m à l'altitude lissée (`GradeAdjustment.slices`) ; les seuils de
///   « montée » (+2 %) et « descente » (−2 %) sont documentés ci-dessous.
public enum ElevationAnalyzer {

    /// v7 : altitude lissée sur 20 s et pondérée par sa précision ; une référence très imprécise (reprise
    /// après une pause) cède sa place dès qu'une mesure fiable arrive, au lieu de bloquer le reste de la séance.
    /// v6 : pentes et répartition du terrain sur des tronçons lissés d'environ 60 m. D'un point GPS au
    /// suivant (3 m), une erreur d'altitude de 50 cm donnait déjà une « côte » de 17 %.
    /// v4 : filtre commun aux splits et rupture après 60 s sans mesure.
    /// v3 : précision verticale et découpage des portions valides. v2 (IW-UI-01-C02) : priorité aux métadonnées HealthKit de l'activité
    /// (HKMetadataKeyElevationAscended / Descended) pour le dénivelé ; le calcul
    /// GPS n'est plus qu'un repli documenté. Jamais l'inverse.
    public static let formulaVersion = 7

    /// Deadband anti-bruit en mètres (même valeur que les splits, cohérence).
    public static let deadbandMeters = 2.0
    /// Seuil de pente (fraction) au-delà duquel un tronçon est « en montée ».
    public static let uphillSlopeThreshold = 0.02
    /// Seuil de pente (fraction) en dessous duquel un tronçon est « en descente ».
    public static let downhillSlopeThreshold = -0.02

    /// Ne pas estimer une variation d'altitude à travers un long trou GPS.
    public static let maxGapSeconds: TimeInterval = 60

    /// Une variation retenue par le filtre global, répartissable dans le temps.
    /// Les intervalles sont contigus dans chaque portion de GPS valide.
    struct ElevationSegment {
        let start: Date
        let end: Date
        let delta: Double
    }

    /// Précision verticale annoncée, en mètres ; 0 si elle est inconnue.
    static func uncertainty(_ point: GPSSample) -> Double {
        point.verticalAccuracy.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
    }

    /// Moyenne des altitudes : un relevé deux fois plus précis compte quatre fois plus.
    static func weighted_altitude(_ points: ArraySlice<GPSSample>) -> Double {
        if points.count == 1, let only = points.first { return only.altitude }
        var sum = 0.0, weights = 0.0
        for point in points {
            let accuracy = uncertainty(point) > 0 ? max(1, uncertainty(point)) : 3
            let weight = 1 / (accuracy * accuracy)
            sum += point.altitude * weight
            weights += weight
        }
        return weights > 0 ? sum / weights : 0
    }

    /// Altitudes lissées. La fenêtre reste centrée, donc plus courte près des bords : une montée régulière
    /// garde exactement sa hauteur.
    static func smoothed_altitudes(_ points: [GPSSample]) -> [Double] {
        guard let start = points.first?.timestamp, let end = points.last?.timestamp else { return [] }
        var low = 0, high = 0
        return points.indices.map { index in
            let time = points[index].timestamp
            let half = min(ElevationGainTracker.windowSeconds / 2, time.timeIntervalSince(start), end.timeIntervalSince(time))
            low = index; high = index
            while low > 0, time.timeIntervalSince(points[low - 1].timestamp) <= half { low -= 1 }
            while high + 1 < points.count, points[high + 1].timestamp.timeIntervalSince(time) <= half { high += 1 }
            return weighted_altitude(points[low...high])
        }
    }

    /// Filtre unique partagé par le rapport et les splits. Seuil appliqué une fois
    /// au tracé entier, jamais réinitialisé aux frontières artificielles des splits.
    /// Une variation retenue est répartie linéairement entre ses deux références.
    static func gps_segments(_ points: [GPSSample]) -> [ElevationSegment] {
        var segments: [ElevationSegment] = []
        var portion: [GPSSample] = []

        func finish_portion() {
            defer { portion = [] }
            guard let first = portion.first else { return }
            let altitudes = smoothed_altitudes(portion)
            // Chaque relevé est comparé au dernier retenu.
            var anchor = (time: first.timestamp, altitude: altitudes[0], uncertainty: uncertainty(first))
            for (point, altitude) in zip(portion, altitudes).dropFirst() {
                let delta = altitude - anchor.altitude, precision = uncertainty(point)
                // Une variation plus petite que la précision verticale annoncée
                // reste indiscernable du bruit GPS.
                if delta.isFinite, abs(delta) > max(deadbandMeters, anchor.uncertainty, precision) {
                    segments.append(ElevationSegment(start: anchor.time, end: point.timestamp, delta: delta))
                    anchor = (point.timestamp, altitude, precision)
                } else if precision < anchor.uncertainty / 2 {
                    segments.append(ElevationSegment(start: anchor.time, end: point.timestamp, delta: 0))
                    anchor = (point.timestamp, altitude, precision)
                }
            }
            if let last = portion.last, last.timestamp > anchor.time {
                segments.append(ElevationSegment(start: anchor.time, end: last.timestamp, delta: 0))
            }
        }

        for point in points {
            guard point.hasValidAltitude else { finish_portion(); continue }
            if let previous = portion.last, point.timestamp.timeIntervalSince(previous.timestamp) > maxGapSeconds { finish_portion() }
            portion.append(point)
        }
        finish_portion()
        return segments
    }

    /// Intégration de l'estimation GPS sur une fenêtre temporelle. La somme
    /// de fenêtres adjacentes est égale à la même estimation sur leur union.
    /// nil signifie aucune portion mesurée, 0 signifie une portion sans variation retenue.
    static func totals(_ segments: [ElevationSegment], from: Date, to: Date) -> (gain: Double, loss: Double)? {
        var gain = 0.0
        var loss = 0.0
        var covered = false
        for segment in segments {
            if segment.end <= from { continue }
            if segment.start >= to { break }
            let overlap = min(to, segment.end).timeIntervalSince(max(from, segment.start))
            let duration = segment.end.timeIntervalSince(segment.start)
            if overlap > 0, duration > 0 {
                covered = true
                let delta = segment.delta * (overlap / duration)
                gain += max(0, delta)
                loss += max(0, -delta)
            }
        }
        return covered ? (gain, loss) : nil
    }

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
        let segments = gps_segments(points)
        let hasValidPair = !segments.isEmpty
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
            // Le même filtre global alimente les cumuls de séance et les splits.
            for segment in segments {
                positive += max(0, segment.delta)
                negative += max(0, -segment.delta)
            }
            // Pentes par tronçon + distances catégorisées.
            for portion in points.split(whereSeparator: { !$0.hasValidAltitude }) {
                for slice in GradeAdjustment.slices(Array(portion)) where slice.meters > 0 {
                    let slope = slice.climb / slice.meters
                    if slope > Self.uphillSlopeThreshold {
                        uphillDistance += slice.meters
                        maxUphill = max(maxUphill ?? slope, slope)
                    } else if slope < Self.downhillSlopeThreshold {
                        downhillDistance += slice.meters
                        maxDownhill = min(maxDownhill ?? slope, slope)
                    } else {
                        flatDistance += slice.meters
                    }
                }
            }
            if totalHorizontal > 0, validAltitudes.count == points.count,
               !zip(points, points.dropFirst()).contains(where: { $0.1.timestamp.timeIntervalSince($0.0.timestamp) > maxGapSeconds }), let net {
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
        var limitations = "Altitude GPS : estimation, deadband \(Int(Self.deadbandMeters)) m. Les tronçons sans altitude valide ou avec un trou GPS de plus de 60 s ne sont pas classés."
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
