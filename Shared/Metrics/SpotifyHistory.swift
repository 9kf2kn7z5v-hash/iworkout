import Foundation

/// Réponse « titres récemment écoutés » de Spotify.
public enum SpotifyHistory {
    private struct Reply: Decodable { let items: [Play] }
    private struct Play: Decodable { let track: Track, played_at: String }
    private struct Track: Decodable { let name: String, duration_ms: Double, artists: [Named], album: Named? }
    private struct Named: Decodable { let name: String }

    /// Spotify ne documente pas si `played_at` est le début ou la fin ; d'après ses utilisateurs, un titre n'est
    /// inscrit qu'une fois terminé. À confirmer sur un vrai compte.
    public static func tracks(_ data: Data) throws -> [HeardTrack] {
        let precise = ISO8601DateFormatter(), plain = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return HeardTrack.timed(try JSONDecoder().decode(Reply.self, from: data).items.compactMap { play in
            guard let end = precise.date(from: play.played_at) ?? plain.date(from: play.played_at) else { return nil }
            let title = play.track.name, artist = play.track.artists.map(\.name).joined(separator: ", "), album = play.track.album?.name
            return (end, play.track.duration_ms / 1_000, { HeardTrack(start: $0, end: $1, title: title, artist: artist.isEmpty ? nil : artist, album: album, source: .spotify) })
        })
    }
}
