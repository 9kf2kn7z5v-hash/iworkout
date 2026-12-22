import Foundation

/// Prévision météo courante sur une zone approximative.
@MainActor
public final class WatchWeatherService {
    public init() {}

    public func fetch_current(latitude: Double, longitude: Double) async throws -> WeatherSnapshot {
        if let snapshot = await ArchiveWeatherService.fetch_current_forecast(latitude: latitude, longitude: longitude) {
            return snapshot
        }
        throw URLError(.cannotLoadFromNetwork)
    }
}
