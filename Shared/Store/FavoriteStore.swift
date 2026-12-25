import Foundation

/// Séance mise en favori. Le résumé est conservé : le favori s'affiche même si la liste
/// des activités n'est pas encore remontée jusqu'à lui.
public struct FavoriteSession: Codable, Hashable, Sendable, Identifiable {
    /// Tous les identifiants connus de la séance (iWorkout et Santé), pour la reconnaître après un import.
    public let keys: Set<String>
    public let summary: RunningSession
    public let addedAt: Date
    public var id: UUID { summary.id }

    public init(_ entry: HistoryEntry, addedAt: Date = Date()) {
        keys = entry.favoriteKeys
        self.addedAt = addedAt
        switch entry {
        case .session(let session): summary = session.summarized()
        case .healthWorkout(let workout):
            summary = HealthWorkoutImporter.summary_session(workout)
                ?? RunningSession(id: UUID(), startDate: workout.startDate, endDate: workout.endDate, sourceDevice: HealthWorkoutImporter.sourceDevice)
        }
    }
}

extension HistoryEntry {
    public var favoriteKeys: Set<String> {
        switch self {
        case .session(let session): Set([session.id.uuidString, session.healthKitUUID].compactMap { $0?.uppercased() })
        case .healthWorkout(let workout): [workout.id.uppercased()]
        }
    }
}

public struct FavoriteList: Codable, Equatable, Sendable {
    public private(set) var items: [FavoriteSession] = []

    public init() {}

    public func contains(_ entry: HistoryEntry) -> Bool {
        let keys = entry.favoriteKeys
        return items.contains { !$0.keys.isDisjoint(with: keys) }
    }

    /// Ajoute ou retire. Renvoie vrai si la séance est désormais en favori.
    @discardableResult
    public mutating func toggle(_ entry: HistoryEntry, at date: Date = Date()) -> Bool {
        let keys = entry.favoriteKeys
        if contains(entry) {
            items.removeAll { !$0.keys.isDisjoint(with: keys) }
            return false
        }
        items.append(FavoriteSession(entry, addedAt: date))
        return true
    }

    /// Entrées à afficher, plus récentes d'abord ; la version à jour de l'historique est préférée au résumé.
    public func entries(in history: [HistoryEntry]) -> [HistoryEntry] {
        items.map { item in
            history.first { !$0.favoriteKeys.isDisjoint(with: item.keys) } ?? .session(item.summary)
        }.sorted { $0.startDate > $1.startDate }
    }
}

public struct FavoriteStore: Sendable {
    private let url: URL

    public init(directory: URL? = nil) {
        let folder = directory ?? StorageLocation.support.appendingPathComponent("iWorkout", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("favorites.json")
    }

    public func load() -> FavoriteList {
        guard let data = try? Data(contentsOf: url) else { return FavoriteList() }
        if let list = try? JSONDecoder().decode(FavoriteList.self, from: data) { return list }
        // Fichier illisible : il est mis de côté, jamais écrasé.
        let aside = url.deletingPathExtension().appendingPathExtension("illisible-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return FavoriteList()
    }

    public func save(_ list: FavoriteList) throws {
        try JSONEncoder().encode(list).write(to: url, options: .atomic)
    }
}
