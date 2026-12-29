import Foundation

/// Motif de rejet d'un point GPS par le filtre.
public enum GPSRejectReason: String, Sendable {
    /// Précision horizontale absente ou hors du seuil maximal.
    case badAccuracy
    /// Latitude/longitude absentes ou hors domaine géographique.
    case invalidCoordinate
    /// Point trop proche dans le temps du dernier point accepté (dédoublonnage).
    case tooSoon
    /// Déplacement incohérent avec la vitesse maximale plausible sur l'intervalle.
    case jump
}

/// Résultat de l'évaluation d'un point GPS.
public enum GPSFilterOutcome: Equatable, Sendable {
    case accepted
    case rejected(GPSRejectReason)
}

/// Filtre de points GPS : écarte le bruit et détecte les coupures de signal.
/// Logique pure et testable sans matériel. Règles appliquées, dans l'ordre :
/// - précision horizontale dans (0, maxAccuracyMeters] ;
/// - intervalle minimal entre deux points acceptés (dédoublonnage) ;
/// - déplacement ≤ maxPlausibleSpeedMs × intervalle × jumpToleranceFactor
///   (un coureur ne peut pas dépasser cette vitesse, au-delà = artefact GPS).
/// Un point rejeté ne déplace jamais la référence : le prochain bon point est
/// comparé au dernier point accepté, ce qui évite toute dérive du tracé.
public struct GPSPointFilter: Sendable {

    public var maxAccuracyMeters: Double
    public var maxPlausibleSpeedMs: Double
    public var jumpToleranceFactor: Double
    /// Au-delà de cet intervalle entre deux points acceptés, on compte une coupure GPS.
    public var gapThresholdSeconds: TimeInterval
    /// Intervalle minimal entre deux points acceptés (secondes).
    public var minIntervalSeconds: TimeInterval

    private var lastAccepted: GPSSample?
    private(set) public var rejectedCount: Int = 0
    private(set) public var gaps: [TimeInterval] = []

    public init(
        maxAccuracyMeters: Double = 30,
        maxPlausibleSpeedMs: Double = 12,
        jumpToleranceFactor: Double = 2.0,
        gapThresholdSeconds: TimeInterval = 5,
        minIntervalSeconds: TimeInterval = 0.5
    ) {
        self.maxAccuracyMeters = maxAccuracyMeters
        self.maxPlausibleSpeedMs = maxPlausibleSpeedMs
        self.jumpToleranceFactor = jumpToleranceFactor
        self.gapThresholdSeconds = gapThresholdSeconds
        self.minIntervalSeconds = minIntervalSeconds
    }

    /// Évalue un point et met à jour l'état interne (référence, compteurs, coupures).
    public mutating func ingest(_ point: GPSSample) -> GPSFilterOutcome {
        var outcome: GPSFilterOutcome
        guard point.hasValidCoordinate, point.timestamp.timeIntervalSinceReferenceDate.isFinite else {
            reject(.invalidCoordinate)
            return .rejected(.invalidCoordinate)
        }
        if is_accuracy_valid(point.horizontalAccuracy) {
            if let last = lastAccepted {
                outcome = evaluate_against(last, point)
            } else {
                accept(point)
                outcome = .accepted
            }
        } else {
            reject(.badAccuracy)
            outcome = .rejected(.badAccuracy)
        }
        return outcome
    }

    /// Réinitialise le filtre (nouvelle séance).
    public mutating func reset() {
        lastAccepted = nil
        rejectedCount = 0
        gaps = []
    }

    /// Reprise après une pause : l'arrêt voulu n'est ni une coupure du GPS, ni un saut.
    public mutating func begin_segment() { lastAccepted = nil }

    private func is_accuracy_valid(_ accuracy: Double) -> Bool {
        accuracy > 0 && accuracy <= maxAccuracyMeters
    }

    private mutating func evaluate_against(_ last: GPSSample, _ point: GPSSample) -> GPSFilterOutcome {
        var outcome: GPSFilterOutcome
        let interval = point.timestamp.timeIntervalSince(last.timestamp)
        if !interval.isFinite || interval <= 0 || interval < minIntervalSeconds {
            reject(.tooSoon)
            outcome = .rejected(.tooSoon)
        } else {
            let distance = RunningMath.haversine_meters(
                from_lat: last.latitude,
                from_lon: last.longitude,
                to_lat: point.latitude,
                to_lon: point.longitude
            )
            let maxAllowedDistance = maxPlausibleSpeedMs * interval * jumpToleranceFactor
            if distance > maxAllowedDistance {
                reject(.jump)
                outcome = .rejected(.jump)
            } else {
                if interval > gapThresholdSeconds {
                    gaps.append(interval)
                }
                accept(point)
                outcome = .accepted
            }
        }
        return outcome
    }

    private mutating func accept(_ point: GPSSample) {
        lastAccepted = point
    }

    private mutating func reject(_ reason: GPSRejectReason) {
        rejectedCount += 1
    }
}
