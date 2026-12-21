import Foundation

/// Entrée persistée du cache d'historique de la montre (IW-01-C01) :
/// les séances locales et activités Santé de la dernière actualisation réussie,
/// avec sa date. Consultable hors ligne quand la requête HealthKit échoue
/// (réseau absent, autorisations refusées, iPhone éteint).
public struct HistoryCache: Codable, Hashable, Sendable {
    /// Date de la dernière actualisation réussie (affichée dans l'interface).
    public var lastUpdated: Date
    /// Séances locales présentes dans le top consultable à la dernière actualisation.
    public var localSessions: [RunningSession]
    /// Activités Santé (toutes sources) présentes dans le top consultable.
    public var healthWorkouts: [HealthWorkout]
    /// Enrichissements des activités importées (clé = identifiant d'activité),
    /// pour la consultation du détail hors ligne (IW-01-C03).
    public var workoutEnrichments: [String: HealthWorkoutEnrichment]
    /// Analyses des séances mises en cache (clé = UUID en chaîne), pour la
    /// consultation du détail hors ligne (IW-01-C03).
    public var sessionAnalyses: [String: SessionAnalysis]

    public init(
        lastUpdated: Date,
        localSessions: [RunningSession],
        healthWorkouts: [HealthWorkout],
        workoutEnrichments: [String: HealthWorkoutEnrichment] = [:],
        sessionAnalyses: [String: SessionAnalysis] = [:]
    ) {
        self.lastUpdated = lastUpdated
        self.localSessions = localSessions
        self.healthWorkouts = healthWorkouts
        self.workoutEnrichments = workoutEnrichments
        self.sessionAnalyses = sessionAnalyses
    }

    /// Décodage rétrocompatible : les caches v1 (sans enrichissements ni analyses)
    /// reçoivent des dictionnaires vides ; aucune donnée existante n'est perdue.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.lastUpdated = try container.decode(Date.self, forKey: .lastUpdated)
        self.localSessions = try container.decode([RunningSession].self, forKey: .localSessions)
        self.healthWorkouts = try container.decode([HealthWorkout].self, forKey: .healthWorkouts)
        self.workoutEnrichments = try container.decodeIfPresent([String: HealthWorkoutEnrichment].self, forKey: .workoutEnrichments) ?? [:]
        self.sessionAnalyses = try container.decodeIfPresent([String: SessionAnalysis].self, forKey: .sessionAnalyses) ?? [:]
    }
}

/// Persistance du cache d'historique de la montre : un fichier JSON atomique.
public struct HistoryCacheStore: Sendable {

    private let fileURL: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.fileURL = directory.appendingPathComponent("watch-history-cache.json")
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("watch-history-cache.json")
        }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    /// Charge le cache (nil si absent ou illisible — jamais d'exception vers l'appelant).
    public func load() -> HistoryCache? {
        var result: HistoryCache?
        if let data = try? Data(contentsOf: fileURL) {
            result = try? JSONDecoder().decode(HistoryCache.self, from: data)
        }
        return result
    }

    /// Sauvegarde le cache (écriture atomique : fichier temporaire puis remplacement).
    public func save(_ cache: HistoryCache) {
        if let data = try? JSONEncoder().encode(cache) {
            let temporaryURL = fileURL.deletingLastPathComponent()
                .appendingPathComponent(UUID().uuidString + ".tmp")
            do {
                try data.write(to: temporaryURL, options: .atomic)
                try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
            } catch {
                try? FileManager.default.removeItem(at: temporaryURL)
            }
        }
    }
}
