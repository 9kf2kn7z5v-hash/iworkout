import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct MediaMatcherTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    private func sound(_ from: Double, _ to: Double?, _ source: NowPlaying.Source = .otherOnWatch) -> MediaEvent {
        MediaEvent(observedAt: at(from), endedAt: to.map(at), title: nil, artist: nil, album: nil, mediaKind: "unknown", playState: "playing",
                   source: source.rawValue, reliabilityNote: "")
    }
    private func track(_ title: String, _ from: Double, _ to: Double) -> HeardTrack {
        HeardTrack(start: at(from), end: at(to), title: title, artist: "A", source: .musicLibrary)
    }

    /// Titres joués par la montre : un son unique devient la suite des titres, sans trou d'une ou deux secondes.
    @Test func splitsASoundIntoItsTracks() {
        let result = MediaMatcher.resolve([sound(5, 610)], with: [track("Deux", 202, 400), track("Un", 0, 200), track("Trois", 401, 700)], sessionEnd: at(610))
        #expect(result.map(\.title) == ["Un", "Deux", "Trois"])
        #expect(result.map(\.observedAt) == [at(5), at(200), at(400)])
        #expect(result.last?.endedAt == at(610))
        #expect(MediaMatcher.found(result) == 3)
    }

    /// Ce que la bibliothèque ne connaît pas reste affiché sans titre.
    @Test func keepsWhatNobodyKnows() {
        let result = MediaMatcher.resolve([sound(0, 1_000)], with: [track("Un", 300, 500)], sessionEnd: at(1_000))
        #expect(result.map(\.title) == [nil, "Un", nil])
        #expect(result.map(\.endedAt) == [at(300), at(500), at(1_000)])
        // Une seconde passe, avec un titre arrivé plus tard de la montre, ne touche pas au premier.
        let later = MediaMatcher.resolve(result, with: [track("Un", 300, 500), track("Zéro", 50, 300)], sessionEnd: at(1_000))
        #expect(later.map(\.title) == [nil, "Zéro", "Un", nil])
    }

    @Test func leavesKnownTitlesAndSilenceAlone() {
        let named = MediaEvent(observedAt: at(0), endedAt: at(100), title: "Déjà lu", artist: nil, album: nil, mediaKind: "music", playState: "playing",
                               source: NowPlaying.Source.music.rawValue, reliabilityNote: "")
        let events = [named, sound(500, 700)]
        #expect(MediaMatcher.resolve(events, with: [track("Un", 0, 100), track("Deux", 200, 400), track("Effleuré", 690, 900)], sessionEnd: at(900)) == events)
        #expect(MediaMatcher.resolve([], with: [track("Un", 0, 100)], sessionEnd: at(900)).isEmpty)
    }

    /// Une écoute encore ouverte s'arrête avec la séance.
    @Test func closesAnOpenSound() {
        #expect(MediaMatcher.resolve([sound(0, nil)], with: [track("Un", -20, 500)], sessionEnd: at(300)).map(\.endedAt) == [at(300)])
    }

    /// La bibliothèque donne la fin d'écoute ; un titre passé avant sa fin ne mord pas sur le précédent.
    @Test func derivesTheStartFromTheEnd() {
        let plays: [(Double, Double, String)] = [(500, 280, "Deux"), (220, 200, "Un"), (560, 240, "Passé")]
        let heard = HeardTrack.timed(plays.map { end, seconds, title in
            (at(end), seconds, { HeardTrack(start: $0, end: $1, title: title, source: .musicLibrary) })
        })
        #expect(heard.map(\.title) == ["Un", "Deux", "Passé"])
        #expect(heard.map(\.start) == [at(20), at(220), at(500)])
    }

    @Test func showsAnInterruptedSoundOnce() {
        #expect(MediaMatcher.joined([sound(0, 5), sound(10, 900), sound(1_000, 1_100)]).map(\.endedAt) == [at(900), at(1_100)])
        #expect(MediaMatcher.joined([sound(0, 5), sound(10, 900, .otherOnPhone)]).count == 2)
    }

    @Test func namesTheApp() {
        #expect(MediaSource.app("iphone-music") == "Apple Music" && MediaSource.app("apple-music-library") == "Apple Music")
        #expect(MediaSource.app("spotify") == "Spotify" && MediaSource.app("watch-other") == nil)
    }

    @Test func readsSpotifyHistory() throws {
        let json = #"{"items":[{"track":{"name":"Lose Yourself","duration_ms":326000,"artists":[{"name":"Eminem"}],"album":{"name":"8 Mile"}},"played_at":"2026-12-28T14:10:00.500Z"},{"track":{"name":"Stan","duration_ms":404000,"artists":[{"name":"Eminem"},{"name":"Dido"}],"album":null},"played_at":"2026-12-28T14:04:00Z"}],"next":null}"#
        let heard = try SpotifyHistory.tracks(Data(json.utf8))
        #expect(heard.map(\.title) == ["Stan", "Lose Yourself"])
        #expect(heard.first?.artist == "Eminem, Dido" && heard.first?.source == .spotify)
        #expect(abs((heard.last?.end.timeIntervalSince(heard.last?.start ?? .now) ?? 0) - 326) < 0.01)
    }

    /// Une séance complétée est réanalysée, les autres gardent leur empreinte.
    @Test func stampChangesOnlyWithFoundTitles() {
        var session = RunningSession(id: UUID(), startDate: start, endDate: at(600), sourceDevice: "watch")
        let empty = DigestStore.stamp(session)
        session.mediaEvents = [sound(0, 600)]
        #expect(DigestStore.stamp(session) == empty)
        session.mediaEvents = MediaMatcher.resolve(session.mediaEvents, with: [track("Un", 0, 600)], sessionEnd: at(600))
        #expect(DigestStore.stamp(session) != empty)
    }
}
