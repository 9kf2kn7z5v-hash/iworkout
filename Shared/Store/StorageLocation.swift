import Foundation

/// Racine des données persistantes de l'app.
///
/// Le mode vérification (`--demo-screen`, builds Debug uniquement) travaille dans
/// un dossier temporaire distinct : le jeu de séances de test remplace le contenu
/// du magasin, il ne doit donc jamais viser les vraies séances d'un appareil.
public enum StorageLocation {

    /// Vrai si le processus travaille sur des données de vérification isolées.
    public static let isIsolated: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--demo-screen")
        #else
        return false
        #endif
    }()

    /// Données durables (sauvegardées avec l'appareil).
    public static let support: URL = isIsolated
        ? isolated("support")
        : (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)

    /// Données recalculables : le système peut les supprimer.
    public static let caches: URL = isIsolated
        ? isolated("caches")
        : (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)

    private static func isolated(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("iWorkoutVerification", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
