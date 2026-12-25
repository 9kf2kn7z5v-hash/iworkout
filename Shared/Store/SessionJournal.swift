import Foundation

/// Local annotations follow a workout across a HealthKit preview, an import and
/// a synchronised recording. Only the canonical identifier is used as the key.
public struct SessionJournal: Codable, Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var title: String
        public var notes: String
        public var intent: SessionIntent?
        public var feeling: String = ""
        public var effort: Int?
        public var tags: String = ""
        public var equipment: UUID?

        public init(session: RunningSession) {
            title = session.name ?? ""
            notes = session.comment ?? ""
            intent = session.intent
        }
    }

    public struct Equipment: Identifiable, Codable, Hashable, Sendable {
        public let id: UUID
        public var name: String
        public var initialMeters: Double
        public var reminderMeters: Double?
        public var retired = false

        public init(name: String, initialMeters: Double = 0, reminderMeters: Double? = nil) {
            id = UUID()
            self.name = name
            self.initialMeters = initialMeters
            self.reminderMeters = reminderMeters
        }
    }

    public enum Period: String, CaseIterable, Sendable {
        case week, month, year
        public var label: String {
            switch self {
            case .week: "Semaine"
            case .month: "Mois"
            case .year: "Année"
            }
        }
        public var component: Calendar.Component {
            switch self {
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }
    }

    public struct Totals: Sendable {
        public var meters = 0.0
        public var duration = 0.0
        public var count = 0
        public var longest = 0.0
        public var effortCount = 0
        public var effortLoad = 0.0
        public var days = Set<Date>()
        public var races = 0
        public var avgPace: Double? { RunningMath.pace_sec_per_km(active_seconds: duration, distance_meters: meters) }
    }

    public var entries: [UUID: Entry] = [:]
    public var equipment: [Equipment] = []
    public var distanceGoals: [String: Double] = [:]
    public init() {}

    public static func key(_ session: RunningSession) -> UUID {
        session.healthKitUUID.flatMap(UUID.init(uuidString:)) ?? session.id
    }

    public func annotated(_ session: RunningSession) -> RunningSession {
        guard let entry = entries[Self.key(session)] else { return session }
        var copy = session
        copy.name = entry.title.isEmpty ? nil : entry.title
        copy.comment = entry.notes.isEmpty ? nil : entry.notes
        copy.intent = entry.intent
        return copy
    }

    /// The caller supplies the same deduplicated catalogue as the records screen.
    public func totals(_ sessions: [RunningSession], period: Period, on date: Date, calendar: Calendar = .current) -> Totals {
        var result = Totals()
        guard let range = calendar.dateInterval(of: period.component, for: date) else { return result }
        var seen = Set<UUID>()
        for s in sessions where s.startDate >= range.start && s.startDate < range.end {
            let key = Self.key(s)
            guard s.dataSource != "iworkout-edit", seen.insert(key).inserted, s.distanceMeters.isFinite,
                  s.distanceMeters >= 0, s.activeDuration.isFinite, s.activeDuration > 0 else { continue }
            result.days.insert(calendar.startOfDay(for: s.startDate))
            result.meters += s.distanceMeters
            result.longest = max(result.longest, s.distanceMeters)
            result.duration += s.activeDuration
            result.count += 1
            if (entries[key].map { $0.intent } ?? s.intent) == .race { result.races += 1 }
            if let effort = entries[key]?.effort, (1...10).contains(effort) {
                result.effortCount += 1
                result.effortLoad += Double(effort) * s.activeDuration / 60
            }
        }
        return result
    }

    public func mileage(_ sessions: [RunningSession]) -> [UUID: Double] {
        var result = Dictionary(equipment.map { ($0.id, $0.initialMeters) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        for s in sessions where s.dataSource != "iworkout-edit" && s.distanceMeters.isFinite && s.distanceMeters > 0 {
            let key = Self.key(s)
            if let gear = entries[key]?.equipment, seen.insert(key).inserted {
                result[gear, default: 0] += s.distanceMeters
            }
        }
        return result
    }
}

public actor SessionJournalStore {
    public static let shared = SessionJournalStore()
    private let file: URL

    public init(directory: URL? = nil) {
        file = (directory ?? StorageLocation.support).appendingPathComponent("SessionJournal-v1.plist")
    }

    public func load() throws -> SessionJournal {
        guard FileManager.default.fileExists(atPath: file.path) else { return SessionJournal() }
        return try PropertyListDecoder().decode(SessionJournal.self, from: Data(contentsOf: file))
    }

    @discardableResult
    public func update(_ change: @Sendable (inout SessionJournal) -> Void) throws -> SessionJournal {
        var journal = try load()
        change(&journal)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = .atomic
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtection)
        #endif
        try encoder.encode(journal).write(to: file, options: options)
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        var url = file
        try url.setResourceValues(resource)
        return journal
    }
}
