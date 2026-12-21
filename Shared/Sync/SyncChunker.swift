import Foundation

/// Morçelage d'une séance encodée pour le transport WatchConnectivity.
/// Les messages transferUserInfo sont limités à 1 Mo ; on morcele bien en dessous
/// (500 Ko par défaut) pour laisser de la marge au surcoût plist/base64.
public enum SyncChunker {

    /// Taille maximale d'un fragment, en octets.
    public static let defaultChunkSize = 500_000

    /// Découpe le JSON d'une séance en fragments numérotés (0-based), même identifiant partout.
    /// Renvoie une liste vide pour une donnée vide.
    public static func chunk(sessionID: UUID, data: Data, chunkSize: Int = defaultChunkSize) -> [SyncPayload] {
        var payloads: [SyncPayload] = []
        if data.isEmpty {
            return payloads
        }
        let size = max(1, chunkSize)
        let total = Int((Double(data.count) / Double(size)).rounded(.up))
        var index = 0
        while index < total {
            let start = index * size
            let end = min(start + size, data.count)
            let slice = data.subdata(in: start..<end)
            payloads.append(.sessionChunk(
                id: sessionID,
                index: index,
                total: total,
                base64: slice.base64EncodedString()
            ))
            index += 1
        }
        return payloads
    }
}

/// Réassemble les fragments d'une séance reçus du téléphone vers la montre ou inversement.
/// Un fragment reçu en double est sans effet (dictionnaire par index) : idempotence.
public struct SyncReassembler: Sendable {

    private struct Bucket: Sendable {
        let total: Int
        var fragments: [Int: String]
    }

    private var fragments: [UUID: Bucket] = [:]

    public init() {}

    /// Nombre de séances partiellement reçues en cours de réassembly.
    public var pendingCount: Int {
        fragments.count
    }

    /// Ajoute un fragment ; renvoie la séance reconstituée quand tous les fragments sont réunis.
    public mutating func add(_ payload: SyncPayload) -> RunningSession? {
        var result: RunningSession?
        if case .sessionChunk(let id, let index, let total, let base64) = payload {
            guard total > 0, index >= 0, index < total,
                  !base64.isEmpty, Data(base64Encoded: base64) != nil else { return nil }
            var bucket = fragments[id] ?? Bucket(total: total, fragments: [:])
            // Un mélange de deux transmissions n'est pas réassemblable.
            if bucket.total != total {
                fragments[id] = nil
                return nil
            }
            if let previous = bucket.fragments[index], previous != base64 {
                fragments[id] = nil
                return nil
            }
            bucket.fragments[index] = base64
            fragments[id] = bucket
            if bucket.fragments.count == total {
                let joined = join(bucket.fragments, total: total)
                fragments[id] = nil
                if let joined, let session = try? JSONDecoder().decode(RunningSession.self, from: joined),
                   session.id == id {
                    result = session
                }
            }
        }
        return result
    }

    /// Abandonne toutes les réunions en cours (ex. nouvelle connexion).
    public mutating func reset() {
        fragments = [:]
    }

    private func join(_ bucket: [Int: String], total: Int) -> Data? {
        var result: Data?
        var joined = Data()
        var complete = true
        var index = 0
        while index < total && complete {
            if let base64 = bucket[index], let piece = Data(base64Encoded: base64) {
                joined.append(piece)
            } else {
                complete = false
            }
            index += 1
        }
        if complete {
            result = joined
        }
        return result
    }
}
