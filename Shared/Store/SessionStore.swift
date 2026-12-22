import Foundation

/// Stockage local des séances : un fichier JSON par séance, écriture atomique.
/// Choix documenté : un store fichier simple plutôt que SwiftData pour garder un contrôle
/// total sur l'idempotence de la synchronisation et un comportement identique iOS/watchOS.
public struct SessionStore: Sendable {

    private let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Sauvegarde une séance (création ou remplacement — idempotent par UUID).
    public func save(_ session: RunningSession) throws {
        let fileURL = url(for: session.id)
        let data = try JSONEncoder().encode(session)
        // Data.write(.atomic) gère à la fois la création et le remplacement.
        try data.write(to: fileURL, options: .atomic)
    }

    /// Archive météo indépendante des séances importées en lecture seule.
    public func save_weather(_ snapshots: [WeatherSnapshot], for id: UUID) throws {
        guard !snapshots.isEmpty else { return }
        let data = try JSONEncoder().encode(snapshots)
        try data.write(to: weather_url(for: id), options: .atomic)
    }

    public func load_weather(for id: UUID) -> [WeatherSnapshot] {
        guard let data = try? Data(contentsOf: weather_url(for: id)),
              let snapshots = try? JSONDecoder().decode([WeatherSnapshot].self, from: data) else { return [] }
        return snapshots
    }

    private func weather_url(for id: UUID) -> URL {
        directory.appendingPathComponent("weather-" + id.uuidString + ".json")
    }

    /// Charge une séance par identifiant (nil si absente ou illisible).
    public func load(id: UUID) -> RunningSession? {
        let fileURL = url(for: id)
        var result: RunningSession?
        if let data = try? Data(contentsOf: fileURL),
           let session = try? JSONDecoder().decode(RunningSession.self, from: data),
           session.id == id {
            result = session
        }
        return result
    }

    /// Toutes les séances, triées par date de début décroissante.
    public func load_all() -> [RunningSession] {
        var sessions: [RunningSession] = []
        let fileManager = FileManager.default
        let contents = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for fileURL in contents {
            // Le snapshot .in-progress.json et les sidecars ne sont pas des
            // séances finalisées et ne doivent jamais être synchronisés/rognés.
            if fileURL.pathExtension == "json",
               let id = UUID(uuidString: fileURL.deletingPathExtension().lastPathComponent),
               let data = try? Data(contentsOf: fileURL),
               let session = try? JSONDecoder().decode(RunningSession.self, from: data),
               session.id == id {
                sessions.append(session)
            }
        }
        return sessions.sorted { $0.startDate > $1.startDate }
    }

    public func delete(id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
    }

    /// Conserve les `limit` séances les plus récentes parmi les séances non protégées
    /// (règle de la montre). Les séances de `protectedIDs` (non synchronisées vers
    /// l'iPhone) ne sont JAMAIS supprimées : la limite de 20 concerne l'historique
    /// consultable, jamais les séances en attente de transfert (IW-01-C01).
    /// Renvoie le nombre de séances supprimées.
    @discardableResult
    public func trim_to(limit: Int, protectedIDs: Set<UUID>) -> Int {
        let sessions = load_all()
        var candidates: [RunningSession] = []
        for session in sessions {
            if !protectedIDs.contains(session.id) {
                candidates.append(session)
            }
        }
        var deletedCount = 0
        let safeLimit = max(0, limit)
        if candidates.count > safeLimit {
            let toDelete = Array(candidates.suffix(from: safeLimit))
            for session in toDelete {
                delete(id: session.id)
                deletedCount += 1
            }
        }
        return deletedCount
    }

    public var count: Int {
        load_all().count
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }
}
