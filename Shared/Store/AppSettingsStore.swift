import Foundation

/// Persistance locale des réglages sur la montre (IW-01-C01) : la source de
/// vérité reste l'iPhone (poussée par synchronisation), mais les derniers
/// réglages reçus sont conservés sur disque pour survivre aux redémarrages
/// sans lien téléphone (autonomie complète).
public struct AppSettingsStore: Sendable {

    private let fileURL: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.fileURL = directory.appendingPathComponent("settings.json")
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("settings.json")
        }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    /// Charge les derniers réglages persistés (nil si jamais reçus → défauts).
    public func load() -> AppSettings? {
        var result: AppSettings?
        if let data = try? Data(contentsOf: fileURL) {
            result = try? JSONDecoder().decode(AppSettings.self, from: data)
        }
        return result
    }

    /// Persiste les réglages courants (écriture atomique).
    public func save(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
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
