import Foundation
import CoreLocation
import WeatherKit

/// Service météo : récupère l'observation courante WeatherKit et la convertit
/// en snapshot horodaté (fetchedAt = maintenant, observedAt = date fournisseur).
@MainActor
public final class WatchWeatherService {

    public init() {}

    /// Récupère la météo actuelle pour une position donnée.
    /// La prévision horaire est demandée en plus : l'intensité de précipitations
    /// n'est fournie que par heure (l'observation courante ne l'expose pas en mm/h).
    public func fetch_current(latitude: Double, longitude: Double) async throws -> WeatherSnapshot {
        let location = CLLocation(latitude: latitude, longitude: longitude)
        // Plusieurs composants demandés : la réponse est un tuple (observation, prévision horaire).
        let (current, hourlyForecast) = try await WeatherService.shared.weather(for: location, including: .current, .hourly)
        return make_snapshot(current, hourly: Array(hourlyForecast), latitude: latitude, longitude: longitude)
    }

    private func make_snapshot(_ current: CurrentWeather, hourly: [HourWeather], latitude: Double, longitude: Double) -> WeatherSnapshot {
        let windFromDegrees = WindMath.normalized_degrees(
            current.wind.direction.converted(to: .degrees).value
        )
        let windSpeedMs = current.wind.speed.converted(to: .metersPerSecond).value
        var windGustMs = 0.0
        if let gust = current.wind.gust {
            windGustMs = gust.converted(to: .metersPerSecond).value
        }
        let snapshot = WeatherSnapshot(
            observedAt: current.date,
            fetchedAt: Date(),
            latitude: latitude,
            longitude: longitude,
            temperatureCelsius: current.temperature.converted(to: .celsius).value,
            apparentTemperatureCelsius: current.apparentTemperature.converted(to: .celsius).value,
            humidity: current.humidity,
            windSpeedMs: windSpeedMs,
            windGustMs: windGustMs,
            windFromDegrees: windFromDegrees,
            conditionCode: current.condition.rawValue,
            symbolName: current.symbolName,
            // UVIndex.value est un entier WeatherKit : conversion Double pour le schéma.
            uvIndex: Double(current.uvIndex.value),
            // Pression au niveau de la mer : 1 hectopascal = 1 hPa.
            pressureHpa: current.pressure.converted(to: .hectopascals).value,
            precipitationIntensityMmH: nearest_precipitation_intensity(hourly, at: current.date)
        )
        return snapshot
    }

    /// Intensité des précipitations (mm/h) de l'heure la plus proche de l'instant donné.
    /// nil si aucune prévision horaire n'est disponible.
    private func nearest_precipitation_intensity(_ hourly: [HourWeather], at date: Date) -> Double? {
        var result: Double?
        var bestEntry: HourWeather?
        for entry in hourly {
            if let candidate = bestEntry {
                let candidateGap = abs(candidate.date.timeIntervalSince(date))
                let entryGap = abs(entry.date.timeIntervalSince(date))
                if entryGap < candidateGap {
                    bestEntry = entry
                }
            } else {
                bestEntry = entry
            }
        }
        if let bestEntry {
            // L'amount est la quantité sur l'heure : en mm, c'est directement l'intensité mm/h.
            result = bestEntry.precipitationAmount.converted(to: .millimeters).value
        }
        return result
    }
}
