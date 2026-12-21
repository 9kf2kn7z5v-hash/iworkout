import Foundation

/// Lot de valeurs HealthKit collectées pendant la séance, transmis au moteur.
/// Valeurs cumulées (distance, calories) et instantanées (cardio, puissance, pas).
public struct HKSampleBatch: Sendable {
    public var date: Date
    /// Fréquence cardiaque la plus récente, en bpm.
    public var heartRateBpm: Double?
    /// Calories actives cumulées, en kcal.
    public var activeEnergyKcal: Double?
    /// Calories basales cumulées, en kcal.
    public var basalEnergyKcal: Double?
    /// Calories totales cumulées (actives + basales), en kcal.
    public var totalEnergyKcal: Double?
    /// Distance cumulée fournie par le système, en mètres.
    public var distanceMeters: Double?
    /// Puissance de course la plus récente, en watts.
    public var powerWatts: Double?
    /// Longueur de pas la plus récente, en mètres (un pas = un appui).
    public var strideLengthMeters: Double?

    public init(date: Date) {
        self.date = date
        self.heartRateBpm = nil
        self.activeEnergyKcal = nil
        self.basalEnergyKcal = nil
        self.totalEnergyKcal = nil
        self.distanceMeters = nil
        self.powerWatts = nil
        self.strideLengthMeters = nil
    }
}
