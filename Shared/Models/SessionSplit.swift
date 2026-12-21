import Foundation

/// Nature d'un segment de séance.
public enum SplitKind: String, Codable, Sendable {
    /// Tranche fixe de 1 km (ou fraction finale).
    case kilometer
    /// Tranche fixe de 500 m.
    case halfKilometer
    /// Tranche fixe de 100 m (uniquement si la densité des données le justifie).
    case hundredMeter
    /// Fraction finale après le dernier seuil complet.
    case finalPartial
    /// Bloc actif compris entre deux événements de pause/reprise.
    case activeBlock
}

/// Segment calculé à partir des données temporelles et de distance réelles
/// (interpolation au franchissement exact du seuil, jamais durée totale ÷ nombre de km).
public struct SessionSplit: Codable, Hashable, Identifiable, Sendable {
    public let index: Int
    public let kind: SplitKind
    public let distanceStartM: Double
    public let distanceEndM: Double
    public var distanceM: Double
    public let startWall: Date
    public let endWall: Date
    /// Durée écoulée (pauses comprises), en secondes.
    public let elapsedSeconds: TimeInterval
    /// Durée active du segment (pauses exclues), en secondes.
    public let activeSeconds: TimeInterval
    public let paceSecPerKm: Double?
    public let speedKmh: Double?
    public let avgHeartRate: Double?
    public let minHeartRate: Double?
    public let maxHeartRate: Double?
    public let avgCadence: Double?
    /// Nombre de pas interpolé sur le segment (nil si pas de série de pas).
    public let steps: Double?
    public let avgStepLengthM: Double?
    public let avgPowerW: Double?
    public let elevationGainM: Double?
    public let elevationLossM: Double?
    public let trace: MetricTrace

    public var id: Int {
        index
    }

    public init(
        index: Int,
        kind: SplitKind,
        distanceStartM: Double,
        distanceEndM: Double,
        distanceM: Double,
        startWall: Date,
        endWall: Date,
        elapsedSeconds: TimeInterval,
        activeSeconds: TimeInterval,
        paceSecPerKm: Double?,
        speedKmh: Double?,
        avgHeartRate: Double?,
        minHeartRate: Double?,
        maxHeartRate: Double?,
        avgCadence: Double?,
        steps: Double?,
        avgStepLengthM: Double?,
        avgPowerW: Double?,
        elevationGainM: Double?,
        elevationLossM: Double?,
        trace: MetricTrace
    ) {
        self.index = index
        self.kind = kind
        self.distanceStartM = distanceStartM
        self.distanceEndM = distanceEndM
        self.distanceM = distanceM
        self.startWall = startWall
        self.endWall = endWall
        self.elapsedSeconds = elapsedSeconds
        self.activeSeconds = activeSeconds
        self.paceSecPerKm = paceSecPerKm
        self.speedKmh = speedKmh
        self.avgHeartRate = avgHeartRate
        self.minHeartRate = minHeartRate
        self.maxHeartRate = maxHeartRate
        self.avgCadence = avgCadence
        self.steps = steps
        self.avgStepLengthM = avgStepLengthM
        self.avgPowerW = avgPowerW
        self.elevationGainM = elevationGainM
        self.elevationLossM = elevationLossM
        self.trace = trace
    }
}
