import Foundation
import Testing
import iWorkoutShared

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
        #expect(gpx.contains("<gpxtpx:cad>170</gpxtpx:cad>"), "cadence attendue dans les extensions")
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
}
