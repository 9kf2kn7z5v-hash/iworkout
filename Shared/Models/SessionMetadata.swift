import Foundation

/// Intention de séance déclarée par l'utilisateur (optionnelle).
public enum SessionIntent: String, Codable, CaseIterable, Sendable {
    case endurance
    case recovery
    case threshold
    case intervals
    case race
    case free

    public var label: String {
        switch self {
        case .endurance:
            return "Endurance"
        case .recovery:
            return "Récupération"
        case .threshold:
            return "Seuil"
        case .intervals:
            return "Fractionné"
        case .race:
            return "Compétition"
        case .free:
            return "Libre"
        }
    }
}

/// Métadonnées techniques de l'environnement matériel/logiciel de la séance.
/// Seules les informations réellement accessibles sont remplies ; le reste reste nil
/// (jamais déduit arbitrairement).
public struct DeviceInfo: Codable, Hashable, Sendable {
    /// Modèle d'Apple Watch tel que fourni par WKInterfaceDevice (ex. « Watch Series 7 »).
    public let watchModel: String?
    /// Version de watchOS (ex. « 26.1 »).
    public let watchOSVersion: String?
    /// Modèle d'iPhone : inaccessible depuis la montre → nil (limitation documentée).
    public let phoneModel: String?
    /// Version d'iOS : inaccessible depuis la montre → nil.
    public let phoneOSVersion: String?
    /// Version marketing de l'app iWorkout ayant enregistré la séance.
    public let appVersion: String?
    /// Numéro de build de l'app.
    public let appBuild: String?
    /// Source principale du GPS : "watch" ou "iphone".
    public let gpsSource: String
    /// true si un capteur externe est détecté (Bluetooth, via les sources HealthKit connues).
    public let externalSensorsDetected: Bool

    public init(
        watchModel: String?,
        watchOSVersion: String?,
        phoneModel: String?,
        phoneOSVersion: String?,
        appVersion: String?,
        appBuild: String?,
        gpsSource: String,
        externalSensorsDetected: Bool
    ) {
        self.watchModel = watchModel
        self.watchOSVersion = watchOSVersion
        self.phoneModel = phoneModel
        self.phoneOSVersion = phoneOSVersion
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.gpsSource = gpsSource
        self.externalSensorsDetected = externalSensorsDetected
    }
}

/// Échantillon ponctuel d'état de connectivité (échantillonnage raisonné, ~1/min).
/// Distinction documentée : Wi-Fi, réseau cellulaire, Internet et lien Watch–iPhone
/// sont des canaux différents ; l'état d'un canal ne se déduit pas d'un autre.
public struct ConnectivitySample: Codable, Hashable, Sendable {
    public let timestamp: Date
    /// Wi-Fi connecté sur l'appareil local.
    public let wifiConnected: Bool
    /// Réseau cellulaire actif sur l'appareil local (type 4G/5G non exposé par l'API publique).
    public let cellularConnected: Bool
    /// Connectivité Internet globale (NWPath.usesInterfaceType).
    public let internetAvailable: Bool
    /// Lien WatchConnectivity vers l'autre appareil (nil si inconnu sur cette plateforme).
    public let watchLinkReachable: Bool?
    /// Description courte du chemin réseau (ex. "wifi", "cellular", "none").
    public let pathDescription: String?

    public init(
        timestamp: Date,
        wifiConnected: Bool,
        cellularConnected: Bool,
        internetAvailable: Bool,
        watchLinkReachable: Bool?,
        pathDescription: String?
    ) {
        self.timestamp = timestamp
        self.wifiConnected = wifiConnected
        self.cellularConnected = cellularConnected
        self.internetAvailable = internetAvailable
        self.watchLinkReachable = watchLinkReachable
        self.pathDescription = pathDescription
    }
}

/// Événement média RÉELLEMENT OBSERVÉ pendant la séance.
/// Limitation documentée : iOS/watchOS n'expose aucune API publique pour lire la lecture
/// des autres applications (Apple Music, Spotify, Podcasts). Seul le centre Now Playing
/// de l'app elle-même est lisible : les médias lancés par iWorkout. Les événements
/// conservés ici sont ceux effectivement observés, avec leur fiabilité.
public struct MediaEvent: Codable, Hashable, Sendable {
    public let observedAt: Date
    /// Fin de l'observation de ce média (remplacé par un autre ou fin de séance).
    public var endedAt: Date?
    public let title: String?
    public let artist: String?
    public let album: String?
    /// Nature déduite des métadonnées disponibles ("music", "podcast", "audiobook", "unknown").
    public let mediaKind: String?
    /// État de lecture au moment de l'observation (« observed » : l'état réel
    /// playing/paused n'est pas exposé par l'API publique Now Playing).
    public let playState: String
    /// Source de l'observation (toujours "mpnowplaying-center" aujourd'hui).
    public let source: String
    /// Note de fiabilité affichée telle quelle.
    public let reliabilityNote: String

    public init(
        observedAt: Date,
        endedAt: Date?,
        title: String?,
        artist: String?,
        album: String?,
        mediaKind: String?,
        playState: String,
        source: String,
        reliabilityNote: String
    ) {
        self.observedAt = observedAt
        self.endedAt = endedAt
        self.title = title
        self.artist = artist
        self.album = album
        self.mediaKind = mediaKind
        self.playState = playState
        self.source = source
        self.reliabilityNote = reliabilityNote
    }
}

/// VO2max connu à la date de la séance (mesure réelle HealthKit antérieure ou égale).
public struct VO2maxInfo: Codable, Hashable, Sendable {
    public let valueMlPerKgMin: Double
    /// Date de la mesure HealthKit ayant fourni la valeur.
    public let sampleDate: Date
    /// Source (toujours "healthkit" : jamais une estimation).
    public let source: String

    public init(valueMlPerKgMin: Double, sampleDate: Date, source: String) {
        self.valueMlPerKgMin = valueMlPerKgMin
        self.sampleDate = sampleDate
        self.source = source
    }
}
