import Foundation

/// Dénivelé positif pendant la séance : même règle que l'analyse de l'iPhone (`ElevationAnalyzer`),
/// avec les seules mesures déjà reçues.
public struct ElevationGainTracker: Sendable {
    /// Durée de la moyenne. Au GPS, l'altitude oscille de 2 à 3 m d'une seconde à l'autre, même à plat.
    public static let windowSeconds: TimeInterval = 20

    public private(set) var gainMeters: Double?
    private var recent: [GPSSample] = []
    private var reference: (altitude: Double, uncertainty: Double)?

    public init() {}

    /// Après une pause, l'altitude repart d'une nouvelle référence : rien n'est compté pendant l'arrêt.
    public mutating func begin_segment() { recent = []; reference = nil }

    public mutating func add(_ point: GPSSample) {
        guard point.hasValidAltitude else { begin_segment(); return }
        if let last = recent.last {
            let gap = point.timestamp.timeIntervalSince(last.timestamp)
            if gap <= 0 { return }
            if gap > ElevationAnalyzer.maxGapSeconds { begin_segment() }
        }
        recent.append(point)
        recent.removeAll { point.timestamp.timeIntervalSince($0.timestamp) > Self.windowSeconds }
        gainMeters = gainMeters ?? 0
        let altitude = ElevationAnalyzer.weighted_altitude(recent[...]), uncertainty = ElevationAnalyzer.uncertainty(point)
        guard let reference else { self.reference = (altitude, uncertainty); return }
        let delta = altitude - reference.altitude
        if abs(delta) > max(ElevationAnalyzer.deadbandMeters, reference.uncertainty, uncertainty) {
            gainMeters! += max(0, delta)
            self.reference = (altitude, uncertainty)
        } else if uncertainty < reference.uncertainty / 2 {
            self.reference = (altitude, uncertainty)
        }
    }
}
