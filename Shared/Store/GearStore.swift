import Foundation

/// Chaussures et vélos. Fichier séparé du journal : il reste lisible iPhone verrouillé,
/// pour signaler une limite atteinte dès que la montre envoie la séance.
public actor GearStore {
    public static let shared = GearStore()
    private let file: URL
    private let journal: SessionJournalStore

    public init(directory: URL? = nil) {
        file = (directory ?? StorageLocation.support).appendingPathComponent("Gear-v1.plist")
        journal = directory.map { SessionJournalStore(directory: $0) } ?? .shared
    }

    /// Tant que rien n'a été enregistré ici, l'équipement vient de l'ancien journal.
    public func load() async throws -> GearLocker {
        guard FileManager.default.fileExists(atPath: file.path) else { return GearLocker(journal: try await journal.load()) }
        return try read()
    }

    private func read() throws -> GearLocker { try PropertyListDecoder().decode(GearLocker.self, from: Data(contentsOf: file)) }

    @discardableResult
    public func update(_ change: @Sendable (inout GearLocker) -> Void) async throws -> GearLocker {
        if !FileManager.default.fileExists(atPath: file.path) {
            let former = GearLocker(journal: try await journal.load())
            // Une autre écriture a pu passer pendant la lecture du journal.
            if !FileManager.default.fileExists(atPath: file.path) { try write(former) }
        }
        let before = try read()
        var locker = before
        change(&locker)
        if locker != before { try write(locker) }
        return locker
    }

    private func write(_ locker: GearLocker) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = .atomic
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try encoder.encode(locker).write(to: file, options: options)
    }
}
