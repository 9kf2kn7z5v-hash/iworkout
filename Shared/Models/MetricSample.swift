import Foundation

/// Valeur d'une série temporelle (cardio, puissance, cadence, allure…).
public struct MetricSample: Codable, Hashable, Sendable {
    public let timestamp: Date
    public let value: Double

    public init(timestamp: Date, value: Double) {
        self.timestamp = timestamp
        self.value = value
    }
}


/// Énergie active mesurée sur un intervalle HealthKit, en kilocalories.
public struct EnergyInterval: Codable, Hashable, Sendable {
    public let start: Date
    public let end: Date
    public let kilocalories: Double

    public init(start: Date, end: Date, kilocalories: Double) {
        self.start = start
        self.end = end
        self.kilocalories = kilocalories
    }
}
