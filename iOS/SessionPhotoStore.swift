import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import iWorkoutShared

/// Photo jointe à une séance : une copie réduite, gardée dans l'app.
struct SessionPhoto: Identifiable, Hashable, Sendable {
    let url: URL
    var id: String { url.lastPathComponent }
}

/// Photos jointes, un dossier par séance. La clé est celle du journal : elle suit la séance
/// entre Santé, l'import et la montre. Les originaux de la photothèque ne sont jamais touchés.
actor SessionPhotoStore {
    static let shared = SessionPhotoStore()
    /// Photos des chaussures et des vélos, un dossier par équipement.
    static let gear = SessionPhotoStore(root: StorageLocation.support.appendingPathComponent("GearPhotos", isDirectory: true))
    /// Assez pour un écran d'iPhone, environ 1 Mo par photo.
    static let largestSide = 2_048

    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { tr("Cette image n’a pas pu être lue.") }
    }

    private let root: URL
    init(root: URL = StorageLocation.support.appendingPathComponent("SessionPhotos", isDirectory: true)) { self.root = root }

    private func folder(_ session: UUID) -> URL { root.appendingPathComponent(session.uuidString, isDirectory: true) }

    /// Dans l'ordre d'ajout : le nom commence par la date.
    func photos(_ session: UUID) -> [SessionPhoto] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(session), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.map(SessionPhoto.init)
    }

    /// Séances qui ont au moins une photo.
    func sessions() -> Set<UUID> {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return Set(folders.compactMap(UUID.init(uuidString:)).filter { !photos($0).isEmpty })
    }

    /// La copie est réencodée : la position et les autres informations de l'original n'y sont pas.
    func add(_ data: Data, to session: UUID) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = Self.reduced(source, side: Self.largestSide),
              let copy = UIImage(cgImage: image).jpegData(compressionQuality: 0.85) else { throw Failure.unreadable }
        try FileManager.default.createDirectory(at: folder(session), withIntermediateDirectories: true)
        let name = String(format: "%013.0f-%@.jpg", Date().timeIntervalSince1970 * 1_000, String(UUID().uuidString.prefix(8)))
        try copy.write(to: folder(session).appendingPathComponent(name), options: [.atomic, .completeFileProtection])
    }

    func remove(_ photo: SessionPhoto) throws { try FileManager.default.removeItem(at: photo.url) }

    /// Image décodée à la taille utile, sans charger l'originale en mémoire.
    nonisolated static func image(_ photo: SessionPhoto, side: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            CGImageSourceCreateWithURL(photo.url as CFURL, nil).flatMap { reduced($0, side: side) }.map { UIImage(cgImage: $0) }
        }.value
    }

    /// Aperçu d'une photo choisie, avant son enregistrement.
    nonisolated static func preview(_ data: Data, side: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            CGImageSourceCreateWithData(data as CFData, nil).flatMap { reduced($0, side: side) }.map { UIImage(cgImage: $0) }
        }.value
    }

    private static func reduced(_ source: CGImageSource, side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side
        ] as CFDictionary)
    }
}
