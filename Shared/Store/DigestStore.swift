import Foundation

/// Cache persistant des empreintes de séances. Entièrement recalculable.
///
/// Le fichier principal pèse plusieurs mégaoctets : une séance de plus s'ajoute au bout d'un petit
/// journal, et le tout n'est réuni que lorsque ce journal a grossi.
public actor DigestStore {
    public struct Entry: Codable, Sendable {
        public let digest: SessionDigest
        /// Identité du contenu source : une séance modifiée redevient à calculer.
        public let stamp: String
        public let computed: Date
        /// Vrai si la source était encore susceptible de se compléter.
        public let provisional: Bool

        public init(digest: SessionDigest, stamp: String, computed: Date, provisional: Bool) {
            self.digest = digest
            self.stamp = stamp
            self.computed = computed
            self.provisional = provisional
        }
    }

    /// Séance que Santé n'a pas pu fournir en entier : elle n'est pas redemandée à chaque actualisation.
    public struct Failure: Codable, Sendable {
        public let stamp: String
        public let attempts: Int
        public let date: Date
        /// 1 h, 4 h, 16 h… puis une fois par semaine.
        public var retry: Date { date.addingTimeInterval(min(7 * 86_400, 3_600 * pow(4, Double(max(0, min(attempts, 6) - 1))))) }
    }

    private struct Archive: Codable {
        var version = SessionDigest.formulaVersion
        var entries: [UUID: Entry] = [:]
        /// Absent des archives plus anciennes, qui restent valables.
        var failures: [UUID: Failure]?
    }

    /// Santé peut recevoir des mesures plusieurs heures après la fin d'une séance.
    public static let settlingDelay: TimeInterval = 36 * 3600
    /// Intervalle minimal avant de relire une séance encore susceptible d'évoluer.
    public static let settlingRetry: TimeInterval = 3 * 3600

    private let url: URL
    private var archive: Archive?
    private var pending: [Change] = []

    /// Une ligne du journal. Sans empreinte ni échec, la séance est retirée.
    private struct Change: Codable {
        var version = SessionDigest.formulaVersion
        let id: UUID
        var entry: Entry?
        var failure: Failure?
    }

    private var journal: URL { url.appendingPathExtension("journal") }
    /// Le fichier existe mais n'a pas pu être lu : il sera fusionné, jamais écrasé.
    private var unread = false

    public init(url: URL? = nil) {
        self.url = url ?? Self.durable_location()
    }

    /// Le dossier des caches peut être vidé par le système, ce qui obligeait à tout refaire.
    /// Les empreintes sont donc conservées avec les données, hors sauvegarde.
    private static func durable_location() -> URL {
        let folder = StorageLocation.support.appendingPathComponent("iWorkout", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("session-digests.plist")
        let former = StorageLocation.caches.appendingPathComponent("session-digests.plist")
        if !FileManager.default.fileExists(atPath: url.path), FileManager.default.fileExists(atPath: former.path) {
            try? FileManager.default.moveItem(at: former, to: url)
        }
        return url
    }

    private func loaded() -> Archive {
        if let archive { return archive }
        let stored = read()
        unread = stored == nil && FileManager.default.fileExists(atPath: url.path)
        var value = stored.flatMap { $0.version == SessionDigest.formulaVersion ? $0 : nil } ?? Archive()
        if unread { return value }
        replay(into: &value)
        archive = value
        return value
    }

    private func read() -> Archive? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        // Un contenu abîmé ou d'un autre format se recalcule ; seul un fichier inaccessible est préservé.
        return (try? PropertyListDecoder().decode(Archive.self, from: data)) ?? Archive()
    }

    /// Une ligne coupée par un arrêt brutal est ignorée : seule cette séance sera recalculée.
    private func replay(into value: inout Archive) {
        guard let data = try? Data(contentsOf: journal) else { return }
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        for line in data.split(separator: 0x0A) {
            guard let change = try? decoder.decode(Change.self, from: line), change.version == SessionDigest.formulaVersion else { continue }
            Self.apply(change, to: &value)
        }
    }

    private static func apply(_ change: Change, to value: inout Archive) {
        if let failure = change.failure {
            value.failures = value.failures ?? [:]
            value.failures?[change.id] = failure
        } else {
            value.entries[change.id] = change.entry
            value.failures?[change.id] = nil
        }
    }

    private func record(_ change: Change) {
        // Modifiée sur place : la recopier à chaque séance ralentissait tout l'historique.
        if archive == nil { archive = loaded() }
        if archive != nil { Self.apply(change, to: &archive!) }
        pending.append(change)
    }

    public func entries() -> [UUID: Entry] { loaded().entries }

    /// Vrai si la dernière lecture a échoué récemment pour ce même contenu.
    public func waiting(now: Date = Date()) -> [UUID: String] {
        (loaded().failures ?? [:]).filter { $0.value.retry > now }.mapValues(\.stamp)
    }

    public func fail(_ id: UUID, stamp: String, now: Date = Date()) {
        let previous = loaded().failures?[id].flatMap { $0.stamp == stamp ? $0.attempts : nil } ?? 0
        record(Change(id: id, failure: Failure(stamp: stamp, attempts: previous + 1, date: now)))
    }

    /// Identité du contenu d'une séance. Pour un enregistrement local la révision suffit ;
    /// pour une activité Santé, ses bornes et ses totaux.
    public static func stamp(_ session: RunningSession) -> String {
        let bounds = "\(session.startDate.timeIntervalSince1970)-\(session.endDate.timeIntervalSince1970)"
        let intent = session.intent?.rawValue ?? "-"
        // Seule la montre note les écoutes : ses séances sont relues une fois pour les y ajouter.
        // Un titre retrouvé après coup change aussi l'empreinte.
        let found = MediaMatcher.found(session.mediaEvents)
        let media = session.sourceDevice == "watch" ? "|media" + (found > 0 ? "\(found)" : "") : ""
        return "\(session.dataSource)|\(session.revision)|\(session.importerVersion ?? 0)|\(bounds)|\(Int(session.distanceMeters.isFinite ? session.distanceMeters : 0))|\(intent)\(media)"
    }

    public static func isCurrent(_ entry: Entry, stamp: String, now: Date = Date()) -> Bool {
        guard entry.stamp == stamp else { return false }
        return !entry.provisional || now.timeIntervalSince(entry.computed) < settlingRetry
    }

    public func set(_ digest: SessionDigest, stamp: String, provisional: Bool, now: Date = Date()) {
        record(Change(id: digest.id, entry: Entry(digest: digest, stamp: stamp, computed: now, provisional: provisional)))
    }

    /// Retire les séances disparues. Appelé seulement après une lecture complète du catalogue.
    public func keep(_ ids: Set<UUID>) {
        for id in loaded().entries.keys where !ids.contains(id) { record(Change(id: id)) }
    }

    public func flush() {
        guard !pending.isEmpty, var archive else { return }
        if !unread, append() { return }
        if unread {
            guard let stored = read() else { return }
            if stored.version == archive.version { archive.entries.merge(stored.entries) { fresh, _ in fresh } }
            self.archive = archive
            unread = false
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(archive) else { return }
        if (try? data.write(to: url, options: SessionStore.protectedWriting)) != nil {
            pending = []
            // Le fichier principal contient tout : relire l'ancien journal par-dessus ne changerait rien.
            try? FileManager.default.removeItem(at: journal)
            Self.exclude_from_backup(url)
        }
    }

    /// Ajoute les changements au journal. Faux s'il est temps de tout réunir, ou si l'écriture a échoué.
    private func append() -> Bool {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        var data = Data()
        for change in pending {
            guard let line = try? encoder.encode(change) else { return false }
            // Le retour précède la ligne : une fin de fichier coupée n'abîme pas la suivante.
            data.append(0x0A)
            data.append(line)
        }
        func size(_ url: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }
        guard size(journal) + data.count <= max(1_000_000, size(url)) else { return false }
        if FileManager.default.fileExists(atPath: journal.path) {
            guard let handle = try? FileHandle(forWritingTo: journal) else { return false }
            defer { try? handle.close() }
            guard (try? handle.seekToEnd()) != nil, (try? handle.write(contentsOf: data)) != nil else { return false }
        } else {
            guard (try? data.write(to: journal, options: SessionStore.protectedWriting)) != nil else { return false }
            Self.exclude_from_backup(journal)
        }
        pending = []
        return true
    }

    private static func exclude_from_backup(_ url: URL) {
        var target = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}
