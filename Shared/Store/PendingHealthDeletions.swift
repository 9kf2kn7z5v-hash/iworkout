import Foundation

/// Copies de séances à effacer de Santé, conservées jusqu'à ce que ce soit fait.
public struct PendingHealthDeletions {
    /// Une copie peut arriver dans Santé après la demande : on la cherche encore pendant ce délai.
    public static let settlingDelay: TimeInterval = 2 * 86_400
    private static let key = "health-deletions-pending"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var dates: [String: Date] {
        get { defaults.dictionary(forKey: Self.key) as? [String: Date] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }

    public var ids: [UUID] { dates.keys.compactMap(UUID.init(uuidString:)).sorted { $0.uuidString < $1.uuidString } }

    public func add(_ ids: [UUID], now: Date = Date()) {
        var all = dates
        for id in ids where all[id.uuidString] == nil { all[id.uuidString] = now }
        dates = all
    }

    public func finish(_ id: UUID) { dates[id.uuidString] = nil }

    /// Copie introuvable : on n'abandonne qu'après le délai.
    public func missing(_ id: UUID, now: Date = Date()) {
        if let date = dates[id.uuidString], now.timeIntervalSince(date) > Self.settlingDelay { finish(id) }
    }
}
