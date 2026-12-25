import Foundation

/// Copie de la séance en cours, relue après un arrêt brutal de l'app.
/// Toutes les opérations passent par la même file, dans l'ordre : une écriture en retard
/// ne peut pas faire réapparaître une séance déjà terminée.
public enum SessionSnapshotStore {
    private static let queue = DispatchQueue(label: "iworkout.snapshot", qos: .utility)

    private static var file: URL {
        StorageLocation.support.appendingPathComponent("iWorkout/sessions/.in-progress.json")
    }

    private static func write(_ session: RunningSession) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(session).write(to: file, options: .atomic)
    }

    /// Écrit avant de rendre la main : pause, fin, passage en arrière-plan.
    public static func save(_ session: RunningSession) throws { try queue.sync { try write(session) } }

    /// Écrit sans bloquer l'affichage ; `completion` reçoit l'erreur éventuelle.
    public static func save(_ session: RunningSession, completion: @escaping @Sendable (Error?) -> Void) {
        queue.async {
            do { try write(session); completion(nil) } catch { completion(error) }
        }
    }

    public static func load() -> RunningSession? {
        queue.sync { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(RunningSession.self, from: $0) } }
    }

    public static func remove() { queue.sync { try? FileManager.default.removeItem(at: file) } }
}
