import Foundation

/// Snapshot périodique de la séance en cours.
/// Permet de ne jamais perdre une séance après un crash ou une interruption système :
/// au démarrage de l'app, un snapshot présent propose « récupérer » ou « abandonner ».
public enum SessionSnapshotStore {

    private static func file_url() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("iWorkout", isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(".in-progress.json")
    }

    /// Sauvegarde le snapshot courant (écriture atomique).
    public static func save(_ session: RunningSession) throws {
        let fileURL = file_url()
        let data = try JSONEncoder().encode(session)
        let temporaryURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".tmp")
        try data.write(to: temporaryURL, options: .atomic)
        try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
    }

    /// Charge le snapshot s'il existe (nil sinon).
    public static func load() -> RunningSession? {
        let fileURL = file_url()
        var result: RunningSession?
        if let data = try? Data(contentsOf: fileURL) {
            result = try? JSONDecoder().decode(RunningSession.self, from: data)
        }
        return result
    }

    /// Supprime le snapshot (après finalisation ou abandon).
    public static func remove() {
        try? FileManager.default.removeItem(at: file_url())
    }
}
