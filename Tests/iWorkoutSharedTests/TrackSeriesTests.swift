import Foundation
import Testing
import iWorkoutShared

@Suite("Séries dérivées du tracé GPS")
struct TrackSeriesTests {

    private func make_point(index: Int, speedMs: Double, altitude: Double = 10, accuracy: Double = 5) -> GPSSample {
        GPSSample(
            timestamp: Date(timeIntervalSince1970: Double(index) * 60),
            latitude: 46.0 + Double(index) * 0.001,
            longitude: -1.0,
            altitude: altitude,
            horizontalAccuracy: accuracy,
            speedMs: speedMs
        )
    }

    @Test("Allure : s/km depuis la vitesse, points sans vitesse exclus")
    func pace_samples() {
        let points = [
            make_point(index: 0, speedMs: 2.5),
            make_point(index: 1, speedMs: -1),
            make_point(index: 2, speedMs: 5.0)
        ]
        let samples = TrackSeries.pace_samples(from: points)
        #expect(samples.count == 2)
        if samples.count == 2 {
            #expect(abs(samples[0].value - 400.0) < 0.001)
            #expect(abs(samples[1].value - 200.0) < 0.001)
        }
    }

    @Test("Altitude sous le niveau marin valide ; altitude non mesurée exclue")
    func altitude_samples() {
        let points = [
            make_point(index: 0, speedMs: 3, altitude: -1),
            make_point(index: 1, speedMs: 3, altitude: 12),
            GPSSample(timestamp: Date(timeIntervalSince1970: 120), latitude: 46, longitude: 2, altitude: 300, horizontalAccuracy: 5, speedMs: 3, verticalAccuracy: -1)
        ]
        let samples = TrackSeries.altitude_samples(from: points)
        #expect(samples.map(\.value) == [-1, 12])
    }

    @Test("Distance GPS ordonnée, coordonnées invalides et doublons exclus")
    func normalized_track() {
        let first = make_point(index: 0, speedMs: 3)
        let next = make_point(index: 1, speedMs: 3)
        let invalid = GPSSample(timestamp: Date(timeIntervalSince1970: 30), latitude: 999, longitude: 2, altitude: 0, horizontalAccuracy: 5, speedMs: 4)
        let samples = TrackSeries.cumulative_distance_samples(from: [next, invalid, first, next])
        #expect(samples.count == 2)
        #expect(samples.first?.timestamp == first.timestamp)
        #expect(samples.last?.timestamp == next.timestamp)
        #expect(abs((samples.last?.value ?? 0) - 111.2) < 1)
    }

    @Test("Précision : valeur nulle exclue")
    func accuracy_samples() {
        let points = [
            make_point(index: 0, speedMs: 3, accuracy: 0),
            make_point(index: 1, speedMs: 3, accuracy: 8)
        ]
        let samples = TrackSeries.accuracy_samples(from: points)
        #expect(samples.count == 1)
        if samples.count == 1 {
            #expect(abs(samples[0].value - 8.0) < 0.001)
        }
    }

    @Test("Distance cumulée : premier point à 0, croissante par segments haversine")
    func cumulative_distance_samples() {
        let points = [
            make_point(index: 0, speedMs: 3),
            make_point(index: 1, speedMs: 3),
            make_point(index: 2, speedMs: 3)
        ]
        let samples = TrackSeries.cumulative_distance_samples(from: points)
        #expect(samples.count == 3)
        if samples.count == 3 {
            #expect(abs(samples[0].value) < 0.001)
            #expect(samples[1].value > 0)
            #expect(samples[2].value > samples[1].value)
        }
    }

    @Test("Moitiés : allures par distance, split signé et pourcentage")
    func half_pace_split() {
        // ~2 km au total ; 1re moitié en 600 s (~5'00"/km), 2e en 480 s (~4'00"/km).
        let points = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0.0, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 600), latitude: 0.009, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 1080), latitude: 0.018, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3)
        ]
        let halves = TrackSeries.half_pace_split(from: points)
        #expect(halves != nil)
        if let halves {
            #expect(abs(halves.firstHalfPaceSecPerKm - 600.0) < 1.0)
            #expect(abs(halves.secondHalfPaceSecPerKm - 480.0) < 1.0)
            #expect(halves.splitSecPerKm < 0)
            #expect(abs((halves.splitPercent ?? 0) - (-20.0)) < 0.5)
        }
    }

    @Test("Moitiés : tracé sans distance → nil")
    func half_pace_split_static_track() {
        // Même position répétée : aucune distance couverte.
        let samePosition = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 46.0, longitude: -1.0, altitude: 10, horizontalAccuracy: 5, speedMs: 0),
            GPSSample(timestamp: Date(timeIntervalSince1970: 60), latitude: 46.0, longitude: -1.0, altitude: 10, horizontalAccuracy: 5, speedMs: 0)
        ]
        #expect(TrackSeries.half_pace_split(from: samePosition) == nil)
    }

    @Test("Allures filtrées : point aberrant lent (arrêt) écarté")
    func filtered_pace_samples_removes_slow_outlier() {
        // Allure médiane ~288 s/km ; un arrêt produit ~3000 s/km (hors plage ×3).
        let normalSpeed = 1000.0 / 288.0
        let points = [
            make_point(index: 0, speedMs: normalSpeed),
            make_point(index: 1, speedMs: normalSpeed),
            make_point(index: 2, speedMs: 1000.0 / 300.0),
            make_point(index: 3, speedMs: 0.33),
            make_point(index: 4, speedMs: normalSpeed)
        ]
        let filtered = TrackSeries.filtered_pace_samples(from: points)
        #expect(filtered.count == 4)
    }

    @Test("Ajustement à la pente : plat ≈ identique, montée → plus rapide")
    func grade_adjusted_pace() {
        // Plat : ~1 km en 300 s (5'00"/km), pas de dénivelé.
        let flat = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0.0, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3.3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 300), latitude: 0.009, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3.3)
        ]
        let flatAdjusted = TrackSeries.grade_adjusted_pace_sec_per_km(from: flat)
        #expect(flatAdjusted != nil)
        if let flatAdjusted {
            #expect(abs(flatAdjusted - 300.0) < 5.0)
        }

        // Montée : même temps, +50 m sur ~1 km (pente ~5 %) → allure ajustée plus rapide.
        let uphill = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0.0, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3.3),
            GPSSample(timestamp: Date(timeIntervalSince1970: 300), latitude: 0.009, longitude: 0.0, altitude: 60, horizontalAccuracy: 5, speedMs: 3.3)
        ]
        let uphillAdjusted = TrackSeries.grade_adjusted_pace_sec_per_km(from: uphill)
        #expect(uphillAdjusted != nil)
        if let uphillAdjusted {
            #expect(uphillAdjusted < 300.0)
        }
    }

    @Test("Meilleur km : le kilomètre le plus rapide est retenu")
    func best_kilometer_pace() {
        // ~2 km : 1er km en 360 s (6'00"), 2e km en 240 s (4'00").
        let points = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0.0, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 2.8),
            GPSSample(timestamp: Date(timeIntervalSince1970: 360), latitude: 0.009, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 2.8),
            GPSSample(timestamp: Date(timeIntervalSince1970: 600), latitude: 0.018, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 4.2)
        ]
        let bestKm = TrackSeries.best_kilometer_pace_sec_per_km(from: points)
        #expect(bestKm != nil)
        if let bestKm {
            #expect(abs(bestKm - 240.0) < 5.0)
        }
    }

    @Test("Meilleur km : moins d'un kilomètre → nil")
    func best_kilometer_pace_too_short() {
        let points = [
            GPSSample(timestamp: Date(timeIntervalSince1970: 0), latitude: 0.0, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3.0),
            GPSSample(timestamp: Date(timeIntervalSince1970: 300), latitude: 0.0045, longitude: 0.0, altitude: 10, horizontalAccuracy: 5, speedMs: 3.0)
        ]
        #expect(TrackSeries.best_kilometer_pace_sec_per_km(from: points) == nil)
    }
}
