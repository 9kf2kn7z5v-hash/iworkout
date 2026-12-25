import Foundation

/// Tracés simplifiés des activités Santé, pour les miniatures de la liste.
/// Une lecture par activité suffit : la liste défile ensuite sans interroger Santé.
///
/// Le fichier est réécrit en entier : il attend donc une pause, ou un quart de contenu nouveau.
/// La limite doit rester bien au-dessus d'un historique réel. À 2 000 pour 3 900 activités, chaque
/// passage éjectait ce que le suivant relisait, et l'app écrivait sans fin.
public actor RouteShapeStore {
    private struct Entry: Codable {
        /// Vide si l'activité n'a pas de parcours.
        let shape: RouteShape
        let used: Date
    }

    private let url: URL
    private let limit: Int
    private var entries: [String: Entry]?
    private var unsaved = 0
    private var changed = Date.distantPast
    private var idle: Task<Void, Never>?
    private static let pause: TimeInterval = 10

    public init(directory: URL? = nil, limit: Int = 50_000) {
        url = (directory ?? StorageLocation.caches).appendingPathComponent("route-shapes.plist")
        self.limit = limit
    }

    public func shape(id: String) -> RouteShape? {
        load()
        return entries?[id]?.shape
    }

    public func set(_ shape: RouteShape, id: String) {
        load()
        entries?[id] = Entry(shape: shape, used: Date())
        unsaved += 1
        changed = Date()
        if unsaved >= max(200, (entries?.count ?? 0) / 4) { flush() } else { flush_when_idle() }
    }

    private func flush_when_idle() {
        guard idle == nil else { return }
        idle = Task { [weak self] in
            repeat { try? await Task.sleep(for: .seconds(Self.pause)) } while await self?.isBusy == true
            await self?.finish_idle()
        }
    }

    private var isBusy: Bool { Date().timeIntervalSince(changed) < Self.pause }

    private func finish_idle() {
        idle = nil
        flush()
    }

    public func flush() {
        guard unsaved > 0, var current = entries else { return }
        if current.count > limit {
            // Un dixième de marge : dépasser la limite d'une entrée ne relance pas un tri à chaque ajout.
            for key in current.sorted(by: { $0.value.used < $1.value.used }).prefix(current.count - limit + limit / 10).map(\.key) { current[key] = nil }
            entries = current
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(current) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? data.write(to: url, options: SessionStore.protectedWriting)) != nil { unsaved = 0 }
    }

    private func load() {
        guard entries == nil else { return }
        entries = (try? Data(contentsOf: url)).flatMap { try? PropertyListDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }
}
