import Foundation

/// Stockage local des séances : un fichier JSON par séance, écriture atomique.
/// Choix documenté : un store fichier simple plutôt que SwiftData pour garder un contrôle
/// total sur l'idempotence de la synchronisation et un comportement identique iOS/watchOS.
public struct SessionStore: Sendable {

    let directory: URL
    /// Index recalculable, tenu hors du dossier des séances pour celles de l'app.
    let indexURL: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
            indexURL = directory.appendingPathComponent("summary-index.plist")
        } else {
            let base = StorageLocation.support
            self.directory = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true)
            indexURL = StorageLocation.caches.appendingPathComponent("session-summary-index.plist")
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Sauvegarde une séance (création ou remplacement — idempotent par UUID).
    /// Un résumé est refusé : il remplacerait les mesures par des séries vides.
    public func save(_ session: RunningSession) throws {
        guard !session.isSummary else { throw SessionStoreError.summaryOnly }
        guard !deleted_ids().contains(session.id) else { throw SessionStoreError.deleted }
        let fileURL = url(for: session.id)
        let data = try JSONEncoder().encode(session)
        // Data.write(.atomic) gère à la fois la création et le remplacement.
        try data.write(to: fileURL, options: .atomic)
    }

    /// Une lecture suivie d'une écriture ne doit pas croiser celle d'un autre fil.
    private static let mutation = NSLock()

    /// Modifie une séance enregistrée à partir de son contenu complet. Renvoie la version
    /// enregistrée, ou nil si la séance est absente, illisible ou inchangée.
    @discardableResult
    public func update(id: UUID, _ change: (inout RunningSession) -> Void) throws -> RunningSession? {
        Self.mutation.lock()
        defer { Self.mutation.unlock() }
        guard let original = load(id: id) else { return nil }
        var session = original
        change(&session)
        guard session != original else { return nil }
        try save(session)
        return session
    }

    /// Enregistre une séance reçue en la réconciliant avec la version locale.
    public func merge(_ incoming: RunningSession) throws -> RunningSession {
        Self.mutation.lock()
        defer { Self.mutation.unlock() }
        let resolved = load(id: incoming.id).map { SessionConflictResolver.resolve(local: $0, incoming: incoming) } ?? incoming
        try save(resolved)
        return resolved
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

    /// Air et pollens de la séance, conservés à côté d'elle comme la météo.
    public func save_air(_ air: AirSnapshot, for id: UUID) throws {
        try JSONEncoder().encode(air).write(to: air_url(for: id), options: .atomic)
    }

    public func load_air(for id: UUID) -> AirSnapshot? {
        (try? Data(contentsOf: air_url(for: id))).flatMap { try? JSONDecoder().decode(AirSnapshot.self, from: $0) }
    }

    private func air_url(for id: UUID) -> URL {
        directory.appendingPathComponent("air-" + id.uuidString + ".json")
    }

    /// Toutes les conditions enregistrées, lues en une fois : la liste et la recherche s'en servent.
    public func load_conditions() -> [UUID: SessionConditions] {
        var result: [UUID: SessionConditions] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasSuffix(".json") {
            let stem = name.dropLast(5)
            if stem.hasPrefix("weather-"), let id = UUID(uuidString: String(stem.dropFirst(8))) {
                if let weather = load_weather(for: id).last { result[id, default: SessionConditions()].weather = weather }
            } else if stem.hasPrefix("air-"), let id = UUID(uuidString: String(stem.dropFirst(4))) {
                if let air = load_air(for: id) { result[id, default: SessionConditions()].air = air }
            }
        }
        return result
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

    /// Vrai si la séance est enregistrée, sans la décoder.
    public func contains(id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: url(for: id).path)
    }

    /// Toutes les séances complètes, triées par date de début décroissante.
    /// Coûteux : préférer `load_summaries()` dès que les séries ne servent pas.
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

    // MARK: - Suppression demandée par l'utilisateur

    private var deletedURL: URL { directory.appendingPathComponent("deleted-sessions.plist") }

    /// Séances effacées par l'utilisateur, et leurs copies dans Santé : ni la montre ni Santé ne les ramènent.
    public func deleted_ids() -> Set<UUID> {
        (try? Data(contentsOf: deletedURL)).flatMap { try? PropertyListDecoder().decode(Set<UUID>.self, from: $0) } ?? []
    }

    #if DEBUG
    /// Démonstration : le jeu de séances de test est recréé à chaque lancement.
    func forget_deletions() { try? FileManager.default.removeItem(at: deletedURL) }
    #endif

    /// Efface une séance et ses fichiers. La décision est notée d'abord : si l'écriture échoue, rien n'est effacé.
    public func erase(_ session: RunningSession) throws {
        Self.mutation.lock()
        defer { Self.mutation.unlock() }
        var ids: Set<UUID> = []
        if FileManager.default.fileExists(atPath: deletedURL.path) {
            ids = try PropertyListDecoder().decode(Set<UUID>.self, from: Data(contentsOf: deletedURL))
        }
        ids.insert(session.id)
        if let copy = session.healthKitUUID.flatMap(UUID.init(uuidString:)) { ids.insert(copy) }
        try PropertyListEncoder().encode(ids).write(to: deletedURL, options: Self.protectedWriting)
        if contains(id: session.id) { try FileManager.default.removeItem(at: url(for: session.id)) }
        for file in [weather_url(for: session.id), air_url(for: session.id)] { try? FileManager.default.removeItem(at: file) }
    }

    /// Conserve les `limit` séances les plus récentes parmi les séances non protégées
    /// (règle de la montre). Les séances de `protectedIDs` (non synchronisées vers
    /// l'iPhone) ne sont JAMAIS supprimées : la limite de 20 concerne l'historique
    /// consultable, jamais les séances en attente de transfert (IW-01-C01).
    /// Renvoie le nombre de séances supprimées.
    @discardableResult
    public func trim_to(limit: Int, protectedIDs: Set<UUID>) -> Int {
        let sessions = load_summaries()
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
        load_summaries().count
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }
}
