import Foundation

/// Un titre retrouvé après la séance, dans la bibliothèque Musique ou dans un compte d'écoute.
public struct HeardTrack: Hashable, Sendable {
    public let start: Date
    public let end: Date
    public let title: String
    public let artist: String?
    public let album: String?
    public let kind: String
    public let source: MediaSource

    public init(start: Date, end: Date, title: String, artist: String? = nil, album: String? = nil, kind: String = "music", source: MediaSource) {
        self.start = start; self.end = end; self.title = title; self.artist = artist; self.album = album; self.kind = kind; self.source = source
    }

    /// Bibliothèques et comptes notent la fin de l'écoute. Le début s'en déduit, sans remonter avant la fin du titre précédent.
    public static func timed(_ plays: [(end: Date, seconds: Double, track: @Sendable (Date, Date) -> HeardTrack)]) -> [HeardTrack] {
        var previous = Date.distantPast
        return plays.sorted { $0.end < $1.end }.compactMap { play in
            let start = max(play.end.addingTimeInterval(-max(0, play.seconds)), previous)
            previous = play.end
            return play.end > start ? play.track(start, play.end) : nil
        }
    }
}

/// Origine d'un titre retrouvé après coup.
public enum MediaSource: String, Codable, Sendable, CaseIterable {
    case musicLibrary = "apple-music-library"
    case spotify

    /// App à afficher pour l'origine d'une écoute ; nil quand iOS ne l'a pas dite.
    public static func app(_ source: String?) -> String? {
        switch source {
        case NowPlaying.Source.music.rawValue, musicLibrary.rawValue: "Apple Music"
        case spotify.rawValue: "Spotify"
        default: nil
        }
    }
}

/// Donne un titre aux sons que le système n'a pas su nommer pendant la séance.
public enum MediaMatcher {
    /// Entre deux titres, un écart plus court est un enchaînement, pas une autre écoute.
    static let tolerance: TimeInterval = 15

    public static func isUnnamed(_ event: MediaEvent) -> Bool {
        event.title == nil && [NowPlaying.Source.otherOnPhone.rawValue, NowPlaying.Source.otherOnWatch.rawValue].contains(event.source)
    }

    /// Titres retrouvés après coup : leur nombre change quand une séance est complétée.
    public static func found(_ events: [MediaEvent]) -> Int { events.count { MediaSource(rawValue: $0.source) != nil } }

    /// Remplace chaque son sans titre par les titres entendus au même moment. Ce qui reste sans réponse est conservé,
    /// et rien n'est ajouté là où la montre n'a entendu aucun son.
    public static func resolve(_ events: [MediaEvent], with heard: [HeardTrack], sessionEnd: Date) -> [MediaEvent] {
        guard !heard.isEmpty else { return events }
        let heard = heard.sorted { $0.start < $1.start }
        return events.flatMap { event -> [MediaEvent] in
            guard isUnnamed(event) else { return [event] }
            let end = event.endedAt ?? sessionEnd
            var cursor = event.observedAt, result: [MediaEvent] = []
            for track in heard where min(track.end, end).timeIntervalSince(max(track.start, event.observedAt)) > tolerance {
                var from = max(track.start, cursor)
                let to = min(track.end, end)
                guard to > from else { continue }
                if from.timeIntervalSince(cursor) > tolerance { result.append(part(of: event, cursor, from)) } else { from = cursor }
                result.append(MediaEvent(observedAt: from, endedAt: to, title: track.title, artist: track.artist, album: track.album, mediaKind: track.kind,
                                         playState: event.playState, source: track.source.rawValue,
                                         reliabilityNote: "Titre retrouvé après la séance dans \(MediaSource.app(track.source.rawValue) ?? "ton compte")."))
                cursor = to
            }
            guard !result.isEmpty else { return [event] }
            if end.timeIntervalSince(cursor) > tolerance { result.append(part(of: event, cursor, end)) } else { result[result.count - 1].endedAt = end }
            return result
        }
    }

    private static func part(of event: MediaEvent, _ start: Date, _ end: Date) -> MediaEvent {
        MediaEvent(observedAt: start, endedAt: end, title: nil, artist: nil, album: nil, mediaKind: event.mediaKind, playState: event.playState,
                   source: event.source, reliabilityNote: event.reliabilityNote)
    }

    /// Pour l'affichage : un son sans titre coupé quelques secondes n'est montré qu'une fois.
    static func joined(_ events: [MediaEvent]) -> [MediaEvent] {
        events.reduce(into: []) { result, event in
            if let last = result.last, isUnnamed(last), isUnnamed(event), last.source == event.source, let end = last.endedAt,
               event.observedAt.timeIntervalSince(end) <= tolerance {
                result[result.count - 1].endedAt = event.endedAt
            } else { result.append(event) }
        }
    }
}
