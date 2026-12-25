import Foundation

/// Fusion d'activités. Les originales ne sont ni modifiées ni supprimées : elles sont masquées
/// tant que la fusion existe et réapparaissent quand elle est annulée.
public struct MergedActivity: Codable, Hashable, Sendable, Identifiable {
    /// Séance réunie, enregistrée comme les autres.
    public let id: UUID
    /// Identifiants iWorkout et Santé des activités réunies.
    public let sources: Set<String>
    public let count: Int
    public let created: Date

    public init(id: UUID, entries: [HistoryEntry], created: Date = Date()) {
        self.id = id
        sources = entries.reduce(into: []) { $0.formUnion($1.favoriteKeys) }
        count = entries.count
        self.created = created
    }
}

public struct MergedActivities: Codable, Equatable, Sendable {
    /// Origine portée par une séance réunie.
    public static let dataSource = "iworkout-merge"

    public private(set) var items: [MergedActivity] = []
    public init() {}

    public var hidden: Set<String> { items.reduce(into: []) { $0.formUnion($1.sources) } }
    public func item(_ id: UUID) -> MergedActivity? { items.first { $0.id == id } }
    public mutating func add(_ item: MergedActivity) { items.append(item) }
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    public func visible(_ sessions: [RunningSession]) -> [RunningSession] {
        let hidden = self.hidden
        guard !hidden.isEmpty else { return sessions }
        return sessions.filter { HistoryEntry.session($0).favoriteKeys.isDisjoint(with: hidden) }
    }

    public func visible(_ workouts: [HealthWorkout]) -> [HealthWorkout] {
        let hidden = self.hidden
        return hidden.isEmpty ? workouts : workouts.filter { !hidden.contains($0.id.uppercased()) }
    }
}

public struct MergedActivityStore: Sendable {
    private let url: URL

    public init(directory: URL? = nil) {
        let folder = directory ?? StorageLocation.support.appendingPathComponent("iWorkout", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("merged-activities.json")
    }

    public func load() -> MergedActivities {
        guard let data = try? Data(contentsOf: url) else { return MergedActivities() }
        if let list = try? JSONDecoder().decode(MergedActivities.self, from: data) { return list }
        // Fichier illisible : mis de côté, jamais écrasé.
        try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("illisible-\(Int(Date().timeIntervalSince1970)).json"))
        return MergedActivities()
    }

    public func save(_ list: MergedActivities) throws {
        try JSONEncoder().encode(list).write(to: url, options: .atomic)
    }
}
