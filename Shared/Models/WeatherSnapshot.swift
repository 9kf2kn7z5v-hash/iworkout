import Foundation

/// Provenance d'une observation météo (IW-UI-01-C02) : jamais mélangée à
/// l'affichage sans étiquette.
public enum WeatherSnapshotSource: String, Codable, Hashable, Sendable {
    /// Observation réellement enregistrée par iWorkout pendant la séance.
    case recorded
    /// Métadonnées météo portées sur le HKWorkout par la source (app native).
    case healthKitMetadata
    /// Archive historique Open-Meteo (date + position de la séance).
    case openMeteoArchive
    /// Prévision courante Open-Meteo sur une zone approximative.
    case openMeteoForecast

    public var label: String {
        switch self {
        case .recorded:
            return tr("Enregistrée par iWorkout")
        case .healthKitMetadata:
            return tr("Métadonnées Santé de l'activité")
        case .openMeteoArchive:
            return tr("Archive Open-Meteo")
        case .openMeteoForecast:
            return tr("Prévision Open-Meteo")
        }
    }
}

/// Observation météo horodatée et géolocalisée.
/// `windFromDegrees` est la direction de PROVENANCE (convention météorologique) ;
/// la direction de déplacement du vent est fournie par `travelDirectionDegrees`.
public struct WeatherSnapshot: Codable, Hashable, Sendable {
    /// Date de l'observation telle que fournie par le fournisseur.
    public let observedAt: Date
    /// Date à laquelle l'application a récupéré l'observation.
    public let fetchedAt: Date
    public let latitude: Double
    public let longitude: Double
    /// Température en °C.
    public let temperatureCelsius: Double
    /// Température ressentie en °C (égale à la température si le ressenti n'est pas fourni).
    public let apparentTemperatureCelsius: Double
    /// Humidité relative, entre 0 et 1 (nil si non fournie : jamais un zéro fictif).
    public let humidity: Double?
    /// Vitesse moyenne du vent en m/s (nil si non fournie).
    public let windSpeedMs: Double?
    /// Vitesse des rafales en m/s (nil si non fournies).
    public let windGustMs: Double?
    /// Direction de provenance du vent en degrés (0 = nord, sens horaire ; nil si non fournie).
    public let windFromDegrees: Double?
    /// Code de condition WeatherKit (ex. "clear", "rain").
    public let conditionCode: String
    /// Symbole SF correspondant à la condition.
    public let symbolName: String
    /// Indice UV (schéma v2, nil si non fourni par l'observation).
    public let uvIndex: Double?
    /// Pression atmosphérique en hPa (schéma v2, depuis la prévision horaire la plus proche).
    public let pressureHpa: Double?
    /// Intensité des précipitations en mm/h (schéma v2, nil si aucune).
    public let precipitationIntensityMmH: Double?
    /// Provenance de l'observation (IW-UI-01-C02 ; absente dans les données v1/v2).
    public let source: WeatherSnapshotSource
    /// Date de la complétion des champs manquants via l'archive Open-Meteo
    /// (IW-UI-01-C04 §12 ; nil si jamais complétée) : évite toute re-requête.
    public let archiveBackfilledAt: Date?

    public init(
        observedAt: Date,
        fetchedAt: Date,
        latitude: Double,
        longitude: Double,
        temperatureCelsius: Double,
        apparentTemperatureCelsius: Double,
        humidity: Double? = nil,
        windSpeedMs: Double? = nil,
        windGustMs: Double? = nil,
        windFromDegrees: Double? = nil,
        conditionCode: String,
        symbolName: String,
        uvIndex: Double? = nil,
        pressureHpa: Double? = nil,
        precipitationIntensityMmH: Double? = nil,
        source: WeatherSnapshotSource = .recorded,
        archiveBackfilledAt: Date? = nil
    ) {
        self.observedAt = observedAt
        self.fetchedAt = fetchedAt
        self.latitude = latitude
        self.longitude = longitude
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperatureCelsius = apparentTemperatureCelsius
        self.humidity = humidity
        self.windSpeedMs = windSpeedMs
        self.windGustMs = windGustMs
        self.windFromDegrees = windFromDegrees
        self.conditionCode = conditionCode
        self.symbolName = symbolName
        self.uvIndex = uvIndex
        self.pressureHpa = pressureHpa
        self.precipitationIntensityMmH = precipitationIntensityMmH
        self.source = source
        self.archiveBackfilledAt = archiveBackfilledAt
    }

    /// Décodage rétrocompatible : les observations antérieures à C02 (sans clé
    /// `source`) sont des observations enregistrées par iWorkout pendant la séance.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.observedAt = try container.decode(Date.self, forKey: .observedAt)
        self.fetchedAt = try container.decode(Date.self, forKey: .fetchedAt)
        self.latitude = try container.decode(Double.self, forKey: .latitude)
        self.longitude = try container.decode(Double.self, forKey: .longitude)
        self.temperatureCelsius = try container.decode(Double.self, forKey: .temperatureCelsius)
        self.apparentTemperatureCelsius = try container.decode(Double.self, forKey: .apparentTemperatureCelsius)
        self.humidity = try container.decodeIfPresent(Double.self, forKey: .humidity)
        self.windSpeedMs = try container.decodeIfPresent(Double.self, forKey: .windSpeedMs)
        self.windGustMs = try container.decodeIfPresent(Double.self, forKey: .windGustMs)
        self.windFromDegrees = try container.decodeIfPresent(Double.self, forKey: .windFromDegrees)
        self.conditionCode = try container.decode(String.self, forKey: .conditionCode)
        self.symbolName = try container.decode(String.self, forKey: .symbolName)
        self.uvIndex = try container.decodeIfPresent(Double.self, forKey: .uvIndex)
        self.pressureHpa = try container.decodeIfPresent(Double.self, forKey: .pressureHpa)
        self.precipitationIntensityMmH = try container.decodeIfPresent(Double.self, forKey: .precipitationIntensityMmH)
        self.source = try container.decodeIfPresent(WeatherSnapshotSource.self, forKey: .source) ?? .recorded
        self.archiveBackfilledAt = try container.decodeIfPresent(Date.self, forKey: .archiveBackfilledAt)
    }

    /// Direction de DÉPLACEMENT du vent en degrés : provenance + 180°.
    /// C'est ce sens qui doit être représenté par la flèche de la boussole
    /// (nil si la direction de provenance n'est pas fournie).
    public var travelDirectionDegrees: Double? {
        var result: Double?
        if let windFromDegrees {
            result = WindMath.travel_direction(from_degrees: windFromDegrees)
        }
        return result
    }

    /// Copie avec le champ humidité remplacé (complétion champ par champ,
    /// IW-UI-01-C04 §12) ; tous les autres champs sont conservés à l'identique.
    public func with_humidity(_ humidity: Double?) -> WeatherSnapshot {
        WeatherSnapshot(
            observedAt: observedAt,
            fetchedAt: fetchedAt,
            latitude: latitude,
            longitude: longitude,
            temperatureCelsius: temperatureCelsius,
            apparentTemperatureCelsius: apparentTemperatureCelsius,
            humidity: humidity,
            windSpeedMs: windSpeedMs,
            windGustMs: windGustMs,
            windFromDegrees: windFromDegrees,
            conditionCode: conditionCode,
            symbolName: symbolName,
            uvIndex: uvIndex,
            pressureHpa: pressureHpa,
            precipitationIntensityMmH: precipitationIntensityMmH,
            source: source,
            archiveBackfilledAt: archiveBackfilledAt
        )
    }
}
