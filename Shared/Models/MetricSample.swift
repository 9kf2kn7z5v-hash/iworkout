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
