import Foundation
import MediaPlayer
import iWorkoutShared

/// Titres écoutés, relus après la séance. La bibliothèque Musique note la fin de chaque lecture, y compris
/// celles de la montre une fois synchronisées ; elle ne garde que la dernière lecture de chaque titre.
/// Les podcasts n'y sont pas utilisables : iOS liste les épisodes téléchargés, sans date ni position d'écoute (vérifié le 29/12/2026).
enum MediaHistory {
    /// Titres entendus dans l'intervalle, toutes sources confondues. À appeler hors du fil d'affichage.
    static func heard(in span: DateInterval) async -> [HeardTrack] {
        let library = music(in: span)
        return library + ((try? await SpotifyAccount.shared.heard(in: span)) ?? [])
    }

    private static func music(in span: DateInterval) -> [HeardTrack] {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return [] }
        // Un titre commencé pendant la séance peut finir après elle.
        let limit = span.end.addingTimeInterval(3_600)
        return HeardTrack.timed((MPMediaQuery.songs().items ?? []).compactMap { item in
            guard let end = item.lastPlayedDate, end > span.start, end < limit, let title = item.title, !title.isEmpty else { return nil }
            let artist = item.artist, album = item.albumTitle, kind = PhoneNowPlaying.kind(item.mediaType)
            return (end, item.playbackDuration, { HeardTrack(start: $0, end: $1, title: title, artist: artist, album: album, kind: kind, source: .musicLibrary) })
        })
    }
}
