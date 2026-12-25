import Foundation

/// A split is committed atomically. The files are never indexed by SessionStore,
/// synced to the watch or inserted in HealthKit.
public struct SessionEdition: Codable, Sendable, Identifiable {
    public struct Journal: Codable, Sendable {
        public var shoes = ""
        public var tags = ""
        public var feeling = ""
        public var exertion: Int?
        public var photos: [Data] = []
        public init() {}
    }

    public let id: UUID
    public let created: Date
    public let operation: String
    public let edits: [ActivityEdit]
    public let journal: Journal

    public init(operation: String, edits: [ActivityEdit], journal: Journal = Journal()) {
        self.id = UUID()
        self.created = Date()
        self.operation = operation
        self.edits = edits
        self.journal = journal
    }

    public struct IndexEntry: Codable, Sendable, Identifiable {
        public let id: UUID
        public let created: Date
        public let title: String
        public let operation: String
        public let sources: [UUID]
        public let sport: String
        public let shoes: String
        public let tags: String
        public let meters: Double
        public let count: Int
    }

    public var summary: IndexEntry {
        .init(id: id, created: created, title: edits.first?.session.name ?? operation, operation: operation,
              sources: Array(Set(edits.flatMap(\.spans).map(\.source) + edits.compactMap(\.parentID))), sport: edits.first?.session.activityTypeName ?? "",
              shoes: journal.shoes, tags: journal.tags, meters: edits.reduce(0) { $0 + $1.session.distanceMeters }, count: edits.count)
    }
}

public actor EditedSessionsStore {
    public static let shared = EditedSessionsStore()
    private let directory: URL
    private let files = FileManager.default

    public init(directory: URL? = nil) {
        self.directory = directory ?? StorageLocation.support.appendingPathComponent("SessionEditions", isDirectory: true)
    }

    private func path(_ id: UUID, archived: Bool) -> URL {
        directory.appendingPathComponent(id.uuidString + (archived ? ".archive" : ".edition"), isDirectory: true)
    }

    public func save(_ edition: SessionEdition) throws {
        guard !edition.edits.isEmpty else { throw ActivityEditor.Failure.empty }
        let staging = directory.appendingPathComponent(UUID().uuidString + ".partial", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { if files.fileExists(atPath: staging.path) { try? files.removeItem(at: staging) } }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var options: Data.WritingOptions = .atomic
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtection)
        #endif
        try encoder.encode(edition).write(to: staging.appendingPathComponent("content.plist"), options: options)
        try encoder.encode(edition.summary).write(to: staging.appendingPathComponent("summary.plist"), options: options)
        var folder = staging
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        try folder.setResourceValues(resource)
        try files.moveItem(at: staging, to: path(edition.id, archived: false))
    }

    public func list(archived: Bool = false) throws -> [SessionEdition.IndexEntry] {
        guard files.fileExists(atPath: directory.path) else { return [] }
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try urls.filter { $0.pathExtension == (archived ? "archive" : "edition") }.map {
            let data = try Data(contentsOf: $0.appendingPathComponent("summary.plist"))
            return try PropertyListDecoder().decode(SessionEdition.IndexEntry.self, from: data)
        }.sorted { $0.created > $1.created }
    }

    public func load(_ id: UUID, archived: Bool = false) throws -> SessionEdition {
        let data = try Data(contentsOf: path(id, archived: archived).appendingPathComponent("content.plist"))
        return try PropertyListDecoder().decode(SessionEdition.self, from: data)
    }

    public func setArchived(_ archived: Bool, id: UUID) throws {
        try files.moveItem(at: path(id, archived: !archived), to: path(id, archived: archived))
    }

    /// Only archived, user-confirmed versions may be removed.
    public func deleteArchived(_ id: UUID) throws {
        try files.removeItem(at: path(id, archived: true))
    }
}
