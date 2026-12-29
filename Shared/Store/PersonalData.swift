import Foundation

/// Données saisies par l'utilisateur, impossibles à recalculer ou à relire dans Santé.
public enum DeviceBackup {
    static let personal = ["SessionJournal-v1.plist", "SessionEditions", "iWorkout/Courses"]

    /// Les premières versions excluaient ces fichiers de la sauvegarde de l'iPhone.
    /// La marque reste sur les fichiers déjà écrits : elle est retirée à l'ouverture de l'app.
    /// Renvoie le nombre d'éléments remis dans la sauvegarde.
    @discardableResult
    public static func include(in root: URL = StorageLocation.support) -> Int {
        let files = FileManager.default
        var restored = 0
        for path in personal {
            let item = root.appendingPathComponent(path)
            guard files.fileExists(atPath: item.path) else { continue }
            let content = files.enumerator(at: item, includingPropertiesForKeys: [.isExcludedFromBackupKey])?.compactMap { $0 as? URL } ?? []
            for var url in [item] + content {
                guard (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true else { continue }
                var values = URLResourceValues()
                values.isExcludedFromBackup = false
                if (try? url.setResourceValues(values)) != nil { restored += 1 }
            }
        }
        return restored
    }
}

/// Copie de toutes les données de l'app dans une archive ZIP.
public enum DataExport {
    /// Recalculés, ou utiles seulement à la synchronisation. Tout autre fichier est exporté :
    /// un nouveau stockage ne peut donc pas être oublié sans bruit.
    static let skipped: Set<String> = ["session-digests.plist", "session-digests.plist.journal", "watch-history-cache.json",
                                       "synced-sessions.json", "outbox"]
    /// Clés du système, suivi des envois Strava et anciennes communes, déjà réunies dans `places.plist`.
    static let skippedPreferences = ["Apple", "NS", "AK", "com.apple.", "strava-", "workout-place-"]

    /// Un fichier illisible arrête l'export : une archive incomplète ne doit pas passer pour complète.
    public static func archive(root: URL = StorageLocation.support, preferences: [String: Any] = [:],
                               in folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("iWorkoutExport", isDirectory: true),
                               now: Date = Date()) throws -> URL {
        let files = FileManager.default
        // L'archive précédente contient des données personnelles : elle ne reste pas.
        if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let name = "iWorkout-" + day.string(from: now)
        let staging = folder.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        try copy(root, to: staging.appendingPathComponent("Donnees", isDirectory: true))
        let kept = preferences.filter { key, _ in !skippedPreferences.contains { key.hasPrefix($0) } }
        try PropertyListSerialization.data(fromPropertyList: kept, format: .xml, options: 0)
            .write(to: staging.appendingPathComponent("Reglages.plist"), options: .atomic)
        try Data(notice(now).utf8).write(to: staging.appendingPathComponent("LISEZ-MOI.txt"), options: .atomic)

        let archive = folder.appendingPathComponent(name + ".zip")
        var coordination: NSError?
        var result: Result<Void, any Error>?
        // Le système remet un dossier déjà compressé quand il est lu pour un envoi.
        NSFileCoordinator().coordinate(readingItemAt: staging, options: .forUploading, error: &coordination) { zip in
            result = Result { try files.copyItem(at: zip, to: archive) }
        }
        if let coordination { throw coordination }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
        return archive
    }

    private static func copy(_ source: URL, to target: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        guard files.fileExists(atPath: source.path) else { return }
        for name in try files.contentsOfDirectory(atPath: source.path)
        where !name.hasPrefix(".") && !name.hasSuffix(".partial") && !skipped.contains(name) {
            let item = source.appendingPathComponent(name), destination = target.appendingPathComponent(name)
            var isFolder: ObjCBool = false
            // Supprimé depuis la lecture du dossier : il n'y a plus rien à copier.
            guard files.fileExists(atPath: item.path, isDirectory: &isFolder) else { continue }
            if isFolder.boolValue {
                try copy(item, to: destination)
            } else {
                do { try files.copyItem(at: item, to: destination) } catch where !files.fileExists(atPath: item.path) { continue }
            }
        }
    }

    private static func notice(_ now: Date) -> String {
        """
        Export iWorkout du \(now.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "fr_FR"))))

        Donnees/SessionJournal-v1.plist   titres, commentaires, ressentis et objectifs
        Donnees/SessionEditions           séances corrigées, découpées ou fusionnées
        Donnees/SessionPhotos             photos jointes aux séances
        Donnees/iWorkout/sessions         séances enregistrées avec iWorkout, météo comprise
        Donnees/iWorkout/Courses          parcours
        Donnees/Gear-v1.plist             chaussures, vélos et accessoires
        Donnees/Strength-v1.plist         muscles et séries corrigés sur l’iPhone
        Donnees/training-programs-v1.json entraînements, calendrier et objectifs
        Reglages.plist                    réglages de l’app

        Un fichier absent signifie que l’app n’avait rien à y ranger.
        Les activités et mesures lues dans Santé ne sont pas copiées : elles restent dans l’app Santé.
        La connexion Strava n’est pas exportée.
        iWorkout ne sait pas encore relire cette archive.

        Ce dossier contient des positions GPS et des données de santé. Garde-le dans un endroit sûr.
        """
    }
}
