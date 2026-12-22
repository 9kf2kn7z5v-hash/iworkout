import Foundation
import Testing
import iWorkoutShared

@Suite("DistanceSeriesResolver")
struct DistanceSeriesResolverTests {

    /// Séance « v1 » : tracé GPS rectiligne ~2 km, FC, aucune série de distance enregistrée.
    private func make_v1_session() -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let latitudeStep = 2000.0 / 111320.0 / 10.0
        var points: [GPSSample] = []
        for index in 0...10 {
            points.append(GPSSample(
                timestamp: start.addingTimeInterval(Double(index) * 60),
                latitude: 48.85 + latitudeStep * Double(index),
                longitude: 2.35,
                altitude: 35,
                horizontalAccuracy: 8,
                speedMs: 3.3
            ))
        }
        let heartRate: [MetricSample] = (0...600).filter { $0 % 10 == 0 }.map { seconds in
            MetricSample(timestamp: start.addingTimeInterval(TimeInterval(seconds)), value: 140 + Double(seconds) / 60.0)
        }
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(600), sourceDevice: "watch")
        session.gpsPoints = points
        session.heartRateSamples = heartRate
        session.distanceMeters = GPSMath.track_length_meters(points)
        session.activeDuration = 600
        return session
    }

    @Test("Série enregistrée présente → prioritaire (provenance recorded)")
    func recorded_series_preferred() {
        var session = make_v1_session()
        let start = session.startDate
        session.distanceSamples = [
            MetricSample(timestamp: start, value: 0),
            MetricSample(timestamp: start.addingTimeInterval(600), value: session.distanceMeters)
        ]
        let resolved = DistanceSeriesResolver.resolve(session)
        #expect(resolved.source == .recorded)
        #expect(resolved.samples.count == 2)
    }

    @Test("Série enregistrée partielle : préférer un GPS complet cohérent avec le total")
    func incomplete_recorded_series() {
        var session = make_v1_session()
        session.distanceSamples = [
            MetricSample(timestamp: session.startDate, value: 0),
            MetricSample(timestamp: session.endDate, value: session.distanceMeters * 0.8)
        ]
        let resolved = DistanceSeriesResolver.resolve(session)
        #expect(resolved.source == .derivedFromGps)
        #expect(abs((resolved.samples.last?.value ?? 0) - session.distanceMeters) < 0.01)
    }

    @Test("Sans série enregistrée → dérivée du tracé GPS (cumul monotone, fin = longueur du tracé)")
    func derived_from_gps_track() {
        let session = make_v1_session()
        let resolved = DistanceSeriesResolver.resolve(session)
        #expect(resolved.source == .derivedFromGps)
        #expect(resolved.samples.count == session.gpsPoints.count)
        if let last = resolved.samples.last {
            let trackLength = GPSMath.track_length_meters(session.gpsPoints)
            #expect(abs(last.value - trackLength) < 0.01, "fin de série : \(last.value), tracé : \(trackLength)")
        }
        for index in 1..<resolved.samples.count {
            #expect(resolved.samples[index].value >= resolved.samples[index - 1].value, "série non décroissante")
        }
    }

    @Test("Ni série ni tracé exploitable → vide (provenance none)")
    func none_without_data() {
        let session = RunningSession(id: UUID(), startDate: Date(), endDate: Date(), sourceDevice: "watch")
        let resolved = DistanceSeriesResolver.resolve(session)
        #expect(resolved.source == .none)
        #expect(resolved.samples.isEmpty)
    }

    @Test("Un seul point GPS → insuffisant (provenance none)")
    func single_gps_point_insufficient() {
        var session = make_v1_session()
        session.gpsPoints = [session.gpsPoints[0]]
        let resolved = DistanceSeriesResolver.resolve(session)
        #expect(resolved.source == .none)
    }
}

@Suite("Séance antérieure au schéma v2")
struct PreV2SessionAnalysisTests {

    /// Même séance « v1 » que le test du résolveur : ~2 km en 10 min à allure constante.
    private func make_v1_session() -> RunningSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let latitudeStep = 2000.0 / 111320.0 / 10.0
        var points: [GPSSample] = []
        for index in 0...10 {
            points.append(GPSSample(
                timestamp: start.addingTimeInterval(Double(index) * 60),
                latitude: 48.85 + latitudeStep * Double(index),
                longitude: 2.35,
                altitude: 35,
                horizontalAccuracy: 8,
                speedMs: 3.3
            ))
        }
        let heartRate: [MetricSample] = (0...600).filter { $0 % 10 == 0 }.map { seconds in
            MetricSample(timestamp: start.addingTimeInterval(TimeInterval(seconds)), value: 140 + Double(seconds) / 60.0)
        }
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(600), sourceDevice: "watch")
        session.gpsPoints = points
        session.heartRateSamples = heartRate
        session.distanceMeters = GPSMath.track_length_meters(points)
        session.activeDuration = 600
        return session
    }

    @Test("Splits, temps standards et provenance calculés depuis le tracé GPS")
    func analysis_derives_distance_from_gps() {
        let session = make_v1_session()
        let parameters = SessionAnalysisCalculator.Parameters(restingHeartRateBpm: 60, maxHeartRateBpm: 190, trimpGender: .male)
        let analysis = SessionAnalysisCalculator.compute(session: session, parameters: parameters)
        #expect(analysis.distanceSeriesSource == .derivedFromGps)
        #expect(analysis.distanceSamples.count >= 2)
        // ~2 km : un kilomètre complet + la fraction finale.
        #expect(analysis.kilometerSplits.count >= 2, "splits obtenus : \(analysis.kilometerSplits.count)")
        #expect(analysis.performance != nil)
        if let first = analysis.kilometerSplits.first, first.kind == .kilometer, let pace = first.paceSecPerKm {
            #expect(pace > 0 && pace < 1200, "allure du 1er km plausible : \(pace) s/km")
        }
    }

    @Test("Qualité : la distance cumulée est signalée comme dérivée du GPS")
    func data_quality_reports_derived_source() {
        let session = make_v1_session()
        let parameters = SessionAnalysisCalculator.Parameters(restingHeartRateBpm: 60, maxHeartRateBpm: 190, trimpGender: .male)
        let analysis = SessionAnalysisCalculator.compute(session: session, parameters: parameters)
        if let quality = analysis.dataQuality {
            var found = false
            for metric in quality.metrics {
                if metric.metricName == "Distance cumulée" {
                    found = true
                    #expect(metric.source == .calculated)
                    #expect(metric.note?.contains("GPS") == true)
                }
            }
            #expect(found, "métrique « Distance cumulée » absente du rapport de qualité")
        }
    }

    @Test("Statistiques étendues : meilleur km disponible pour une séance pré-v2")
    func fleet_stats_use_derived_series() {
        let session = make_v1_session()
        let stats = FleetExtendedStatsCalculator.compute(sessions: [session], settings: AppSettings(), now: session.endDate)
        #expect(stats.bestKilometerPaceSecPerKm != nil, "meilleur km attendu depuis le tracé GPS")
        #expect(!stats.bestStandardTimes.isEmpty, "temps standards attendus depuis le tracé GPS")
    }
}
