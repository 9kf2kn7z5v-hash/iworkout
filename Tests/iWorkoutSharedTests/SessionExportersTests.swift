import Foundation
import Testing
@testable import iWorkoutShared

@Suite("SessionExporters")
struct SessionExportersTests {

    /// Séance de test : 2 km à 5 m/s avec GPS, FC et un média observé.
    private func make_session() -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(400), sourceDevice: "watch")
        session.distanceMeters = 2000
        session.activeDuration = 400
        session.totalDuration = 400
        session.gpsPoints = SplitTestFactory.flat_track(start: start, durationSeconds: 400, speedMs: 5)
        session.heartRateSamples = SplitTestFactory.heart_rate_series(start: start, durationSeconds: 400, bpm: 150)
        session.cadenceSamples = SplitTestFactory.heart_rate_series(start: start, durationSeconds: 400, bpm: 170)
        session.mediaEvents = [
            MediaEvent(
                observedAt: start.addingTimeInterval(100),
                endedAt: start.addingTimeInterval(200),
                title: "Titre Test",
                artist: "Artiste",
                album: "Album",
                mediaKind: "music",
                playState: "playing",
                source: "mpnowplaying-center",
                reliabilityNote: "média propre à l'app"
            )
        ]
        return session
    }

    @Test("GPX : structure valide, points et extensions FC")
    func gpx_structure() {
        let session = make_session()
        let gpx = SessionExporters.gpx_string(session: session, name: "Sortie test")
        #expect(gpx.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"))
        #expect(gpx.contains("<gpx version=\"1.1\""))
        #expect(gpx.contains("<trk>"))
        #expect(gpx.contains("<trkpt lat=\""))
        #expect(gpx.contains("<ele>"))
        #expect(gpx.contains("<time>"))
        #expect(gpx.contains("<gpxtpx:hr>150</gpxtpx:hr>"), "FC attendue dans les extensions")
        #expect(gpx.contains("<gpxtpx:cad>85</gpxtpx:cad>"), "cadence attendue, comptée sur une jambe")
        #expect(gpx.contains("Sortie test"))
        #expect(gpx.hasSuffix("</gpx>"))
        // Un trkpt par point GPS.
        let count = gpx.components(separatedBy: "<trkpt ").count - 1
        #expect(count == session.gpsPoints.count, "points GPX : \(count)")
    }

    @Test("GPX : échappement XML des caractères spéciaux")
    func gpx_xml_escaping() {
        var session = make_session()
        session.gpsPoints = []
        let gpx = SessionExporters.gpx_string(session: session, name: "A & B <course>")
        #expect(gpx.contains("A &amp; B &lt;course&gt;"))
        #expect(gpx.contains("A & B <course>") == false)
    }

    @Test("CSV : en-tête documenté, une ligne par point GPS + événements")
    func csv_structure() {
        let session = make_session()
        let csv = SessionExporters.csv_string(session: session)
        let lines = csv.components(separatedBy: "\n")
        #expect(lines[0].hasPrefix("# iWorkout export CSV"))
        #expect(lines.contains(SessionExporters.csvHeader))
        // Lignes de données = points GPS ; lignes d'événements = 1 média (+ pauses si présentes).
        let dataLines = lines.filter { $0.hasPrefix("2") || $0.hasPrefix("1") }.count
        #expect(dataLines >= session.gpsPoints.count, "lignes de données : \(dataLines)")
        #expect(csv.contains(",media,"), "événement média attendu")
        #expect(csv.contains("Titre Test"))
    }

    @Test("CSV : colonnes cohérentes (16) sur chaque ligne de données")
    func csv_column_count() {
        let session = make_session()
        let csv = SessionExporters.csv_string(session: session)
        let lines = csv.components(separatedBy: "\n")
        let headerIndex = lines.firstIndex(of: SessionExporters.csvHeader)
        #expect(headerIndex != nil)
        if let headerIndex {
            for line in lines[(headerIndex + 1)..<lines.count] where !line.isEmpty {
                let columns = line.components(separatedBy: ",").count
                #expect(columns == 16, "colonnes obtenues : \(columns) sur « \(line.prefix(40)) »")
            }
        }
    }

    @Test("JSON : round-trip complet de la séance")
    func json_roundtrip() {
        let session = make_session()
        guard let data = SessionExporters.json_data(session: session) else {
            Issue.record("export JSON nul")
            return
        }
        let decoded = try? JSONDecoder().decode(RunningSession.self, from: data)
        #expect(decoded != nil)
        if let decoded {
            #expect(decoded.id == session.id)
            #expect(decoded.distanceMeters == session.distanceMeters)
            #expect(decoded.gpsPoints.count == session.gpsPoints.count)
            #expect(decoded.mediaEvents.count == 1)
        }
    }

    @Test("CSV : vitesse convertie exactement depuis l'allure lissée")
    func csv_speed_from_pace() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = make_session()
        // Allure lissée constante 300 s/km (= 12 km/h) au premier point GPS.
        session.paceSamples = [MetricSample(timestamp: start, value: 300)]
        let csv = SessionExporters.csv_string(session: session)
        let lines = csv.components(separatedBy: "\n")
        let dataLine = lines.first { $0.contains("300") && $0.hasPrefix("1") }
        #expect(dataLine != nil, "ligne avec allure 300 s/km attendue")
        if let dataLine {
            let columns = dataLine.components(separatedBy: ",")
            // Colonne speed_kmh = index 7 (0-based).
            let speedValue = Double(columns[7]) ?? 0
            #expect(abs(speedValue - 12) < 0.1, "vitesse obtenue : \(columns[7])")
        }
    }

    private let base = Date(timeIntervalSince1970: 1_000_000)
    private func point(_ second: Double, latitude: Double = 48.85) -> GPSSample {
        GPSSample(timestamp: base + second, latitude: latitude, longitude: 2.35, altitude: 40, horizontalAccuracy: 5, speedMs: 3, verticalAccuracy: 4)
    }
    private func seconds(_ segments: [[GPSSample]]) -> [[Double]] { segments.map { $0.map { $0.timestamp.timeIntervalSince(base) } } }

    @Test("GPX : une pause coupe le tracé en deux, sans les points pris pendant l'arrêt")
    func gpx_pauses() {
        var session = make_session()
        session.gpsPoints = [10, 20, 30, 40, 50, 60].map { point($0) }
        session.pauses = [PauseInterval(start: base + 25, end: base + 45)]
        #expect(seconds(SessionExporters.track_segments(session)) == [[10, 20], [50, 60]])
        let gpx = SessionExporters.gpx_string(session: session, name: "x")
        #expect(gpx.components(separatedBy: "<trkseg>").count == 3)
        // Deux pauses sans aucun point entre elles : pas de portion vide.
        session.pauses.append(PauseInterval(start: base + 46, end: base + 48))
        #expect(seconds(SessionExporters.track_segments(session)) == [[10, 20], [50, 60]])
        // Pause avant le premier point.
        session.pauses = [PauseInterval(start: base, end: base + 15)]
        #expect(seconds(SessionExporters.track_segments(session)) == [[20, 30, 40, 50, 60]])
    }

    @Test("GPX : points hors séance, en double, en désordre ou invalides écartés")
    func gpx_points() {
        var session = make_session()
        session.gpsPoints = [point(-24), point(20), point(10), point(10), point(30, latitude: 120), point(401)]
        #expect(seconds(SessionExporters.track_segments(session)) == [[10, 20]])
        session.gpsPoints = []
        #expect(SessionExporters.track_segments(session).isEmpty)
    }

    @Test("GPX : la fréquence cardiaque relevée toutes les 7 secondes couvre chaque point, la puissance est hors extension Garmin")
    func gpx_sparse_heart() {
        var session = make_session()
        session.heartRateSamples = stride(from: 0.0, through: 400, by: 7).map { MetricSample(timestamp: base + $0, value: 150) }
        session.powerSamples = [MetricSample(timestamp: base + 100, value: 250)]
        let gpx = SessionExporters.gpx_string(session: session, name: "x")
        #expect(gpx.components(separatedBy: "<gpxtpx:hr>").count - 1 == session.gpsPoints.count)
        #expect(gpx.contains("<power>250</power>"))
        #expect(!gpx.contains("gpxtpx:power"))
        let parser = XMLParser(data: Data(gpx.utf8))
        #expect(parser.parse())
    }

    @Test("Lecture d'une série : plus proche, tolérance, interpolation, bords et désordre")
    func lookup() {
        let series = SeriesLookup([MetricSample(timestamp: base + 10, value: 20), MetricSample(timestamp: base, value: 10)])
        #expect(series.nearest(to: base + 4, within: 5) == 10)
        #expect(series.nearest(to: base + 6, within: 5) == 20)
        #expect(series.nearest(to: base + 13, within: 2) == nil)
        #expect(series.interpolated(at: base + 5) == 15)
        #expect(series.interpolated(at: base - 5) == 10)
        #expect(series.interpolated(at: base + 50) == 20)
        #expect(SeriesLookup([]).nearest(to: base, within: 5) == nil)
        #expect(SeriesLookup([]).interpolated(at: base) == nil)
    }

    @Test("Type Strava : chaque sport garde le sien, un sport inconnu n'est jamais une course", arguments: [
        ("Course à pied", "Run"), ("Course", "Run"), ("Marche", "Walk"), ("Randonnée", "Hike"), ("Cyclisme", "Ride"),
        ("Renforcement musculaire", "WeightTraining"), ("Natation", "Swim"), ("Yoga", "Yoga"), ("Activité", "Workout")
    ])
    func strava_sport(_ activity: String, _ expected: String) {
        #expect(StravaSport.name(for: activity) == expected)
        #expect(WorkoutSport.allCases.allSatisfy { StravaSport.name(for: $0.activityName) != "Workout" })
    }
}
