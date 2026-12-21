import Foundation

/// Suivi des séances accusées réceptionnées par l'iPhone (accusés de
/// synchronisation `sessionAck`). Une séance non accusée est « en attente de
/// transfert » : le trim local ne doit JAMAIS la supprimer (IW-01-C01).
/// Fichier JSON atomique dans Application Support/iWorkout/.
public struct SyncedSessionTracker: Sendable {

    private let fileURL: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.fileURL = directory.appendingPathComponent("synced-sessions.json")
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("synced-sessions.json")
        }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    /// Identifiants des séances déjà chez l'iPhone (vide si aucun accusé persisté).
    public func acked_ids() -> Set<UUID> {
        var result: Set<UUID> = []
        if let data = try? Data(contentsOf: fileURL),
           let rawIDs = try? JSONDecoder().decode([String].self, from: data) {
            for rawID in rawIDs {
                if let id = UUID(uuidString: rawID) {
                    result.insert(id)
                }
            }
        }
        return result
    }

    /// Marque une séance comme accusée (idempotent ; écriture seulement au changement).
    public func mark_acked(_ id: UUID) {
        let current = acked_ids()
        var updated = current
        updated.insert(id)
        if updated != current {
            persist(updated)
        }
    }

    /// Vrai si la séance a été accusée réceptionnée par l'iPhone.
    public func is_acked(_ id: UUID) -> Bool {
        acked_ids().contains(id)
    }

    private func persist(_ ids: Set<UUID>) {
        let rawIDs = ids.map { $0.uuidString }.sorted()
        if let data = try? JSONEncoder().encode(rawIDs) {
            let temporaryURL = fileURL.deletingLastPathComponent()
                .appendingPathComponent(UUID().uuidString + ".tmp")
            do {
                try data.write(to: temporaryURL, options: .atomic)
                try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
            } catch {
                try? FileManager.default.removeItem(at: temporaryURL)
            }
        }
    }
}
