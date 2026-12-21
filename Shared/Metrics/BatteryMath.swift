import Foundation

/// Consommation observée de batterie pendant une séance.
///
/// Attention documentée : la variation de batterie n'est PAS entièrement attribuable
/// à l'application (GPS, luminosité, capteurs, écran, cellulaire, apps en arrière-plan,
/// température, état de la batterie, synchronisation). La valeur est présentée comme
/// une consommation OBSERVÉE pendant la séance.
public enum BatteryMath {

    public static let formulaVersion = 1

    /// Rapport de consommation pour un appareil donné.
    public struct Report: Codable, Hashable, Sendable {
        /// Batterie au démarrage, en % (nil si non mesurable).
        public let startPercent: Double?
        /// Batterie à la fin, en % (nil si non mesurable).
        public let endPercent: Double?
        /// Perte totale en points de % (négative si la batterie a augmenté).
        public let deltaPercent: Double?
        /// Consommation horaire moyenne en points de % / heure (nil si durée nulle).
        public let consumptionPerHour: Double?
        /// true si l'appareil était en charge au moment d'au moins une mesure.
        public let wasCharging: Bool
        /// Durée de la séance en secondes (base du calcul horaire).
        public let durationSeconds: TimeInterval

        public init(
            startPercent: Double?,
            endPercent: Double?,
            deltaPercent: Double?,
            consumptionPerHour: Double?,
            wasCharging: Bool,
            durationSeconds: TimeInterval
        ) {
            self.startPercent = startPercent
            self.endPercent = endPercent
            self.deltaPercent = deltaPercent
            self.consumptionPerHour = consumptionPerHour
            self.wasCharging = wasCharging
            self.durationSeconds = durationSeconds
        }
    }

    /// Calcule le rapport ; les valeurs manquantes restent nil (jamais inventées).
    /// - Parameter chargingAtStart / chargingAtEnd : état de charge aux deux instantanés.
    public static func report(
        startPercent: Double?,
        endPercent: Double?,
        chargingAtStart: Bool,
        chargingAtEnd: Bool,
        durationSeconds: TimeInterval
    ) -> Report {
        var delta: Double?
        var perHour: Double?
        if let startPercent, let endPercent {
            let computedDelta = startPercent - endPercent
            delta = computedDelta
            if durationSeconds > 0 {
                let hours = durationSeconds / 3600.0
                perHour = computedDelta / hours
            }
        }
        return Report(
            startPercent: startPercent,
            endPercent: endPercent,
            deltaPercent: delta,
            consumptionPerHour: perHour,
            wasCharging: chargingAtStart || chargingAtEnd,
            durationSeconds: durationSeconds
        )
    }
}

/// Lecture ponctuelle de batterie d'un appareil.
public struct BatteryReading: Codable, Hashable, Sendable {
    /// Niveau en % (0...100), nil si non mesurable sur cette plateforme.
    public let percent: Double?
    /// true si l'appareil est branché en charge.
    public let isCharging: Bool
    public let timestamp: Date

    public init(percent: Double?, isCharging: Bool, timestamp: Date) {
        self.percent = percent
        self.isCharging = isCharging
        self.timestamp = timestamp
    }
}
