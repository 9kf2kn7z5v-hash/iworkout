import Foundation

/// Ce que l'iPhone ou la montre entend au moment où la montre le demande.
public struct NowPlaying: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        /// App Musique de l'iPhone : le titre est connu.
        case music = "iphone-music"
        /// Une autre app joue du son. Le système ne donne pas son titre.
        case otherOnPhone = "iphone-other"
        case otherOnWatch = "watch-other"
    }

    public let source: Source
    public let title: String?
    public let artist: String?
    public let album: String?
    public let kind: String

    public init(source: Source, title: String? = nil, artist: String? = nil, album: String? = nil, kind: String = "unknown") {
        self.source = source; self.title = title; self.artist = artist; self.album = album; self.kind = kind
    }
}

/// Transforme des relevés répétés en écoutes : un titre qui continue n'est noté qu'une fois.
public struct MediaRecorder: Sendable {
    /// Un relevé de l'iPhone vaut jusqu'au suivant, sans dépasser cette durée.
    public static let freshness: TimeInterval = 20
    private var playing: NowPlaying?

    public init() {}

    /// Note un changement dans `events`. Renvoie true si la liste a changé.
    @discardableResult
    public mutating func observe(_ media: NowPlaying?, at date: Date, in events: inout [MediaEvent]) -> Bool {
        guard media != playing else { return false }
        // Un repère saisi à la main reste ouvert tant qu'aucun titre réel ne le remplace.
        if playing != nil || media != nil { Self.close(&events, at: date) }
        playing = media
        guard let media else { return true }
        events.append(MediaEvent(
            observedAt: date, endedAt: nil, title: media.title, artist: media.artist, album: media.album, mediaKind: media.kind,
            playState: "playing", source: media.source.rawValue,
            reliabilityNote: media.source == .music ? "Titre lu dans l’app Musique de l’iPhone." : "Son d’une autre app : son titre n’est pas communiqué."))
        return true
    }

    public mutating func note(title: String, kind: String, at date: Date, in events: inout [MediaEvent]) {
        Self.close(&events, at: date)
        playing = nil
        events.append(MediaEvent(observedAt: date, endedAt: nil, title: title, artist: nil, album: nil, mediaKind: kind,
                                 playState: "bookmarked", source: "manual", reliabilityNote: "Repère ajouté pendant la séance."))
    }

    public static func close(_ events: inout [MediaEvent], at date: Date) {
        guard let last = events.indices.last, events[last].endedAt == nil else { return }
        events[last].endedAt = date
    }
}
