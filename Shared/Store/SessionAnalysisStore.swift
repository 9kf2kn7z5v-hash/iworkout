import Foundation

/// Stockage des analyses post-séance : un fichier annexe `<id>.analysis.json`
/// à côté du fichier de séance. L'analyse est recalculable ; la supprimer ne touche
/// jamais aux données brutes de la séance.
public struct SessionAnalysisStore: Sendable {

    private let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = base.appendingPathComponent("iWorkout", isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Sauvegarde l'analyse (remplacement idempotent par identifiant de séance).
    public func save(_ analysis: SessionAnalysis) throws {
        let fileURL = url(for: analysis.sessionId)
        let data = try JSONEncoder().encode(analysis)
        let temporaryURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".tmp")
        try data.write(to: temporaryURL, options: .atomic)
        do {
            try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }

    /// Charge l'analyse d'une séance (nil si absente ou illisible).
    public func load(sessionID: UUID) -> SessionAnalysis? {
        let fileURL = url(for: sessionID)
        var result: SessionAnalysis?
        if let data = try? Data(contentsOf: fileURL) {
            result = try? JSONDecoder().decode(SessionAnalysis.self, from: data)
        }
        return result
    }

    public func delete(sessionID: UUID) {
        try? FileManager.default.removeItem(at: url(for: sessionID))
    }

    private func url(for sessionID: UUID) -> URL {
        directory.appendingPathComponent(sessionID.uuidString + ".analysis.json")
    }
}
