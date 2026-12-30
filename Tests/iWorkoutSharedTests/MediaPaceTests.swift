import Foundation
import Testing
@testable import iWorkoutShared

@Suite struct MediaPaceTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// 5 min à 3 m/s, 5 min à 4 m/s, puis 10 min à 3 m/s.
    private func session() -> RunningSession {
        var session = RunningSession(id: UUID(), startDate: start, endDate: at(1_200), sourceDevice: "watch")
        session.activeDuration = 1_200
        session.distanceSamples = [(0, 0), (300, 900), (600, 2_100), (1_200, 3_900)].map { MetricSample(timestamp: at($0.0), value: $0.1) }
        session.distanceMeters = 3_900
        return session
    }

    @Test func comparesATrackWithTheRestOfTheSession() throws {
        var session = session()
        session.mediaEvents = [MediaEvent(observedAt: at(300), endedAt: at(600), title: "Rapide", artist: "A", album: nil, mediaKind: "music",
                                          playState: "playing", source: "iphone-music", reliabilityNote: "")]
        let listen = try #require(MediaPace.listens(session).first)
        #expect(abs(listen.meters - 1_200) < 1)
        #expect(abs((listen.pace ?? 0) - 250) < 0.5)
        #expect(abs((listen.restPace ?? 0) - 1_000 / 3) < 0.5)
        #expect((listen.gap ?? 0) < -80)
    }

    @Test func leavesPausesOut() throws {
        var session = session()
        session.pauses = [PauseInterval(start: at(400), end: at(500))]
        session.mediaEvents = [MediaEvent(observedAt: at(300), endedAt: at(600), title: "Rapide", artist: nil, album: nil, mediaKind: "music",
                                          playState: "playing", source: "iphone-music", reliabilityNote: "")]
        let listen = try #require(MediaPace.listens(session).first)
        #expect(abs(listen.seconds - 200) < 0.5)
        #expect(abs(listen.meters - 800) < 1)
    }

    /// Un podcast qui dure toute la séance n'a rien à quoi se comparer.
    @Test func hasNoGapWithoutARest() throws {
        var session = session()
        session.mediaEvents = [MediaEvent(observedAt: start, endedAt: nil, title: "Podcast", artist: nil, album: nil, mediaKind: "podcast",
                                          playState: "bookmarked", source: "manual", reliabilityNote: "")]
        let listen = try #require(MediaPace.listens(session).first)
        #expect(listen.restPace == nil && listen.gap == nil && listen.pace != nil)
    }

    @Test func groupsATitleAcrossSessions() throws {
        func listen(_ title: String, _ seconds: Double, _ meters: Double, rest: Double?) -> MediaListen {
            MediaListen(start: at(seconds), title: title, artist: "A", kind: "music", seconds: seconds, meters: meters, meanHeart: nil, restPace: rest)
        }
        let result = MediaPace.titles([listen("Lent", 200, 500, rest: 350), listen("Vif", 200, 800, rest: 300), listen("Vif", 100, 400, rest: 270),
                                       listen("Trop court", 20, 90, rest: 300)])
        #expect(result.map(\.title) == ["Vif", "Lent"])
        #expect(result[0].count == 2)
        #expect(abs((result[0].gap ?? 0) - (-50 * 200 - 20 * 100) / 300) < 0.01)
        #expect(MediaPace.titles([listen("Vif", 200, 800, rest: 300)], byArtist: true).first?.title == "A")
    }

    @Test func recorderNotesEachTrackOnce() {
        var recorder = MediaRecorder(), events: [MediaEvent] = []
        let first = NowPlaying(source: .music, title: "Un", artist: "A", kind: "music"), other = NowPlaying(source: .otherOnPhone)
        for second in stride(from: 0.0, to: 30, by: 5) { recorder.observe(first, at: at(second), in: &events) }
        recorder.observe(other, at: at(30), in: &events)
        recorder.observe(nil, at: at(60), in: &events)
        recorder.observe(nil, at: at(65), in: &events)
        #expect(events.count == 2)
        #expect(events[0].endedAt == at(30) && events[1].endedAt == at(60))
        #expect(events[1].title == nil)
    }

    /// Sans lecteur lisible, un repère saisi reste ouvert.
    @Test func manualNoteSurvivesSilence() {
        var recorder = MediaRecorder(), events: [MediaEvent] = []
        recorder.note(title: "Podcast", kind: "podcast", at: start, in: &events)
        recorder.observe(nil, at: at(5), in: &events)
        #expect(events.count == 1 && events[0].endedAt == nil)
        recorder.observe(NowPlaying(source: .music, title: "Un"), at: at(10), in: &events)
        #expect(events.count == 2 && events[0].endedAt == at(10))
    }

    /// Un instantané d'une montre pas encore à jour reste lisible.
    @Test func liveSnapshotWithoutSportDecodes() throws {
        let snapshot = LiveSessionSnapshot(sessionID: UUID(), state: "running", timestamp: start, elapsedActiveSeconds: 1, distanceMeters: 1,
                                           currentPaceSecPerKm: nil, avgPaceSecPerKm: nil, heartRateBpm: nil, zoneIndex: nil, powerWatts: nil,
                                           isPaused: false, latitude: nil, longitude: nil, sport: .walk)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        #expect(json["sport"] as? String == "walk")
        json["sport"] = nil
        let old = try JSONDecoder().decode(LiveSessionSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.sport == nil)
    }

    /// Une marche interrompue de longs arrêts : le « reste » n'est pas une allure, aucun écart n'est annoncé.
    @Test func mostlyStoppedRestGivesNoGap() {
        func listen(_ rest: Double) -> MediaListen {
            MediaListen(start: Date(timeIntervalSince1970: 0), title: "A", artist: nil, kind: "music", seconds: 1_200, meters: 1_900, meanHeart: nil, restPace: rest)
        }
        #expect(listen(4_468).gap == nil && listen(4_468).pace != nil)
        #expect(listen(800).gap.map { $0 < 0 } == true)
    }

    /// Chaque ligne retrouve ses écoutes, par titre ou par artiste.
    @Test func summaryKnowsItsListens() throws {
        func listen(_ title: String, _ artist: String?) -> MediaListen {
            MediaListen(start: Date(timeIntervalSince1970: 0), title: title, artist: artist, kind: "music", seconds: 200, meters: 600, meanHeart: nil, restPace: 340)
        }
        let all = [listen("A", "X"), listen("A", "Y"), listen("B", "X"), listen("C", nil)]
        #expect(MediaPace.titles(all).allSatisfy { row in all.count { row.contains($0, byArtist: false) } == 1 })
        let artist = try #require(MediaPace.titles(all, byArtist: true).first { $0.title == "X" })
        #expect(all.count { artist.contains($0, byArtist: true) } == 2)
    }
}
