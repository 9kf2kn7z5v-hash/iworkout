import Foundation

/// Index des séances enregistrées : agrégats et silhouette du parcours, sans les séries.
///
/// Une séance complète pèse plusieurs centaines de kilo-octets. L'accueil, la liste et
/// les statistiques n'ont besoin que de ses totaux : l'index évite de décoder tout
/// l'historique au lancement. Il est recalculable à tout moment et contrôlé fichier
/// par fichier (date de modification et taille), donc jamais plus ancien que les séances.
public struct SessionIndex: Codable, Sendable {
    /// À incrémenter si le contenu d'un résumé change.
    static let currentVersion = 2

    struct Entry: Codable, Sendable {
        let modified: Date
        let size: Int
        let session: RunningSession
    }

    var version = SessionIndex.currentVersion
    var entries: [UUID: Entry] = [:]
}

public enum SessionStoreError: LocalizedError {
    case summaryOnly, deleted

    public var errorDescription: String? {
        switch self {
        case .summaryOnly: tr("Cette séance n’est chargée qu’en résumé : l’enregistrer effacerait ses mesures.")
        case .deleted: tr("Cette séance a été supprimée.")
        }
    }
}

extension RunningSession {
    /// Copie sans séries. Elle ne peut pas être enregistrée : `SessionStore` la refuse.
    public func summarized() -> RunningSession {
        guard !isSummary else { return self }
        var copy = self
        copy.silhouette = routeShape
        copy.clear_series()
        copy.isSummary = true
        return copy
    }

    /// Vide les séries en gardant tous les agrégats.
    mutating func clear_series() {
        gpsPoints = []
        gpsGaps = []
        heartRateSamples = []
        powerSamples = []
        cadenceSamples = []
        paceSamples = []
        distanceSamples = []
        stepCountSamples = []
        strideLengthSamples = []
        groundContactTimeMsSamples = []
        verticalOscillationCmSamples = []
        runningSpeedSamples = []
        activeEnergyIntervals = nil
        connectivitySamples = []
    }
}

extension SessionStore {
    /// Séances résumées, de la plus récente à la plus ancienne. Seuls les fichiers nouveaux
    /// ou modifiés depuis le dernier index sont décodés, en parallèle.
    public func load_summaries(progress: (@Sendable (Int, Int) -> Void)? = nil) -> [RunningSession] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        var index = (try? Data(contentsOf: indexURL)).flatMap { try? PropertyListDecoder().decode(SessionIndex.self, from: $0) } ?? SessionIndex()
        if index.version != SessionIndex.currentVersion { index = SessionIndex() }

        var fresh = SessionIndex()
        var stale: [(id: UUID, url: URL, modified: Date, size: Int)] = []
        for url in files where url.pathExtension == "json" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let values = try? url.resourceValues(forKeys: keys),
                  let modified = values.contentModificationDate, let size = values.fileSize else { continue }
            if let known = index.entries[id], known.size == size, abs(known.modified.timeIntervalSince(modified)) < 0.001 {
                fresh.entries[id] = known
            } else {
                stale.append((id, url, modified, size))
            }
        }
        if !stale.isEmpty {
            let collected = SummaryCollector(total: stale.count, progress: progress)
            let pending = stale
            DispatchQueue.concurrentPerform(iterations: pending.count) { position in
                let item = pending[position]
                autoreleasepool {
                    guard let data = try? Data(contentsOf: item.url, options: .mappedIfSafe),
                          let session = try? JSONDecoder().decode(RunningSession.self, from: data), session.id == item.id else {
                        collected.add(nil, for: item.id)
                        return
                    }
                    collected.add(.init(modified: item.modified, size: item.size, session: session.summarized()), for: item.id)
                }
            }
            fresh.entries.merge(collected.entries) { _, new in new }
        }
        if !stale.isEmpty || fresh.entries.count != index.entries.count {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let data = try? encoder.encode(fresh) { try? data.write(to: indexURL, options: Self.protectedWriting) }
        }
        return fresh.entries.values.map(\.session).sorted { $0.startDate > $1.startDate }
    }

    /// Identifiants et révisions, suffisants pour la synchronisation.
    public func manifest() -> [(id: UUID, revision: Int)] {
        load_summaries().map { ($0.id, $0.revision) }
    }

    static var protectedWriting: Data.WritingOptions {
        #if os(iOS) || os(watchOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return .atomic
        #endif
    }
}

/// Résultats partagés entre les fils de décodage.
private final class SummaryCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let total: Int
    private let progress: (@Sendable (Int, Int) -> Void)?
    private var done = 0
    private(set) var entries: [UUID: SessionIndex.Entry] = [:]

    init(total: Int, progress: (@Sendable (Int, Int) -> Void)?) {
        self.total = total
        self.progress = progress
    }

    func add(_ entry: SessionIndex.Entry?, for id: UUID) {
        lock.lock()
        done += 1
        let count = done
        if let entry { entries[id] = entry }
        lock.unlock()
        progress?(count, total)
    }
}
