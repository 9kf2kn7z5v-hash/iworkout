import Foundation

/// Entrée du manifeste de synchronisation : une séance persistée sur la montre.
public struct SyncManifestEntry: Codable, Hashable, Sendable {
    public let id: UUID
    public let revision: Int

    public init(id: UUID, revision: Int) {
        self.id = id
        self.revision = revision
    }
}

/// Nature d'un message de synchronisation.
public enum SyncMessageKind: String, Codable, Sendable {
    /// Manifeste des séances persistées (montre → téléphone, contexte d'application).
    case manifest
    case manifestRequest
    /// Liste des identifiants manquants côté téléphone (téléphone → montre).
    case missingRequest
    /// Fragment d'une séance encodée (montre → téléphone).
    case sessionChunk
    /// Accusé de réception après persistance (téléphone → montre).
    case sessionAck
    /// Séances supprimées sur l'iPhone, à effacer aussi de la montre (téléphone → montre).
    case sessionDelete
    /// Paramètres complets (téléphone → montre, source de vérité iPhone).
    case settings
    /// Métriques live de la séance en cours (montre → téléphone, ~5 s).
    case liveUpdate
    /// Commande de contrôle de séance (téléphone → montre).
    case command
    /// Demande d'analyse de séances persistées (montre → téléphone, IW-01-C03) :
    /// l'iPhone calcule ou charge le sidecar de référence et renvoie la réponse.
    case analysisRequest
    /// Réponse d'analyse (téléphone → montre, IW-01-C03) : sidecar codé en base64.
    case analysisResponse
}

/// Action de commande envoyée par l'iPhone à la montre.
public enum SyncCommandAction: String, Codable, Sendable {
    case pause
    case resume
    case stop
}

/// Instantané de la séance en cours, publié par la montre vers l'iPhone (~5 s).
/// Données réelles du moteur uniquement ; aucune valeur n'est estimée ici.
public struct LiveSessionSnapshot: Codable, Hashable, Sendable {
    public let sessionID: UUID
    /// État du moteur ("running", "paused", "ended").
    public let state: String
    public let timestamp: Date
    public let elapsedActiveSeconds: TimeInterval
    public let distanceMeters: Double
    public let currentPaceSecPerKm: Double?
    public let avgPaceSecPerKm: Double?
    public let heartRateBpm: Double?
    public let zoneIndex: Int?
    public let powerWatts: Double?
    public let isPaused: Bool
    public let latitude: Double?
    public let longitude: Double?
    /// Cadence courante en pas/min (nil si non mesurée à cet instant).
    public let cadenceSpm: Double?
    /// Nombre de pas cumulés estimé (Δdistance / longueur de pas).
    public let totalSteps: Double?
    /// Batterie de la montre en % (nil si inconnue).
    public let watchBatteryPercent: Double?
    /// Température de la dernière observation météo (°C, nil si aucune).
    public let temperatureCelsius: Double?
    /// Sport en cours (nil : montre pas encore à jour, donc course).
    public let sport: WorkoutSport?
    /// Muscle et série en cours, en musculation.
    public let strength: StrengthLive?

    public init(
        sessionID: UUID,
        state: String,
        timestamp: Date,
        elapsedActiveSeconds: TimeInterval,
        distanceMeters: Double,
        currentPaceSecPerKm: Double?,
        avgPaceSecPerKm: Double?,
        heartRateBpm: Double?,
        zoneIndex: Int?,
        powerWatts: Double?,
        isPaused: Bool,
        latitude: Double?,
        longitude: Double?,
        cadenceSpm: Double? = nil,
        totalSteps: Double? = nil,
        watchBatteryPercent: Double? = nil,
        temperatureCelsius: Double? = nil,
        sport: WorkoutSport? = nil,
        strength: StrengthLive? = nil
    ) {
        self.sessionID = sessionID
        self.state = state
        self.timestamp = timestamp
        self.elapsedActiveSeconds = elapsedActiveSeconds
        self.distanceMeters = distanceMeters
        self.currentPaceSecPerKm = currentPaceSecPerKm
        self.avgPaceSecPerKm = avgPaceSecPerKm
        self.heartRateBpm = heartRateBpm
        self.zoneIndex = zoneIndex
        self.powerWatts = powerWatts
        self.isPaused = isPaused
        self.latitude = latitude
        self.longitude = longitude
        self.cadenceSpm = cadenceSpm
        self.totalSteps = totalSteps
        self.watchBatteryPercent = watchBatteryPercent
        self.temperatureCelsius = temperatureCelsius
        self.sport = sport
        self.strength = strength
    }

    /// Vrai si cet instantané doit remplacer `current` à l'écran. Un message retardé ne rouvre pas
    /// une séance finie, et la fin d'une ancienne séance ne ferme pas la suivante.
    public func supersedes(_ current: LiveSessionSnapshot?) -> Bool {
        guard let current else { return true }
        guard timestamp >= current.timestamp else { return false }
        if sessionID == current.sessionID { return current.state != "ended" }
        return state != "ended" || current.state == "ended"
    }
}

/// Charge utile d'un message de synchronisation.
public enum SyncPayload: Codable, Sendable {
    case manifest(entries: [SyncManifestEntry])
    case missingRequest(ids: [UUID])
    case sessionChunk(id: UUID, index: Int, total: Int, base64: String)
    case sessionAck(id: UUID, accepted: Bool)
    case sessionDelete(ids: [UUID])
    case settings(json: String)
    case liveUpdate(snapshot: LiveSessionSnapshot)
    case command(id: UUID, action: SyncCommandAction, sentAt: Date)
    /// Identifiants des séances dont l'analyse est demandée (IW-01-C03).
    case analysisRequest(ids: [UUID])
    /// Analyse codée en base64 (nil si inconnue côté téléphone) — IW-01-C03.
    case analysisResponse(id: UUID, accepted: Bool, base64: String?)
}

/// Enveloppe codée envoyée dans transferUserInfo / applicationContext.
/// Sérialisée en JSON puis base64 : une seule clé plist, compatible WatchConnectivity.
public struct SyncEnvelope: Codable, Sendable {
    public let kind: SyncMessageKind
    public let payload: SyncPayload

    public init(kind: SyncMessageKind, payload: SyncPayload) {
        self.kind = kind
        self.payload = payload
    }

    /// Encode l'enveloppe en base64 (prêt pour un dictionnaire userInfo).
    public func encoded_base64() throws -> String {
        let data = try JSONEncoder().encode(self)
        return data.base64EncodedString()
    }

    /// Décode une enveloppe depuis sa représentation base64 (nil si illisible).
    public static func decode(base64: String) -> SyncEnvelope? {
        var result: SyncEnvelope?
        if let data = Data(base64Encoded: base64) {
            result = try? JSONDecoder().decode(SyncEnvelope.self, from: data)
        }
        return result
    }
}
