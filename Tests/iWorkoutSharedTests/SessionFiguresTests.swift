import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Préparation des graphiques d'une séance")
struct SessionFiguresTests {
    private static let start = Date(timeIntervalSince1970: 1_760_000_000)

    /// Course régulière à 3 m/s, une mesure par seconde, coupée par une pause d'une minute.
    private static func session(seconds: Int = 1_800, pause: Range<Int>? = nil) -> RunningSession {
        var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(Double(seconds)), sourceDevice: "watch")
        var meters = 0.0
        for second in 0...seconds {
            let date = start.addingTimeInterval(Double(second))
            let stopped = pause?.contains(second) ?? false
            if !stopped {
                if second > 0 { meters += 3 }
                session.heartRateSamples.append(MetricSample(timestamp: date, value: 140 + Double(second % 20)))
                session.powerSamples.append(MetricSample(timestamp: date, value: 250))
                session.distanceSamples.append(MetricSample(timestamp: date, value: meters))
            }
        }
        if let pause {
            session.pauses = [PauseInterval(start: start.addingTimeInterval(Double(pause.lowerBound)), end: start.addingTimeInterval(Double(pause.upperBound)))]
        }
        session.distanceMeters = meters
        session.activeDuration = Double(seconds - (pause?.count ?? 0))
        session.totalDuration = Double(seconds)
        return session
    }

    @Test("Une pause coupe la courbe sur les deux axes")
    func pauseBreaksBothAxes() {
        let figures = SessionFigures(Self.session(pause: 600..<720))
        #expect(figures.axis == .distance)
        #expect(figures[.heart].time.count == 2)
        #expect(figures[.heart].distance.count == 2)
        // Sur l'axe des distances, les deux portions se touchent sans être reliées.
        let first = figures[.heart].distance[0].points.last?.km ?? 0
        let second = figures[.heart].distance[1].points.first?.km ?? 0
        #expect(abs(first - second) < 0.02)
    }

    @Test("Sans distance horodatée, seul l'axe du temps existe")
    func timeAxisOnly() {
        var session = Self.session()
        session.distanceSamples = []
        let figures = SessionFigures(session)
        #expect(figures.axis == .time)
        #expect(!figures[.heart].time.isEmpty)
        #expect(figures[.heart].distance.isEmpty)
        #expect(figures.halves == nil)
    }

    @Test("Une métrique non mesurée reste vide")
    func missingMetric() {
        let figures = SessionFigures(Self.session())
        #expect(figures[.stride].isEmpty)
        #expect(figures[.elevation].isEmpty)
        #expect(figures.geometry == nil)
        #expect(figures.accuracyDensity.isEmpty)
        #expect(figures.energyRate.isEmpty)
    }

    @Test("La répartition cardiaque culmine à la valeur la plus fréquente")
    func heartPeak() {
        let samples = (0..<600).map { MetricSample(timestamp: Self.start.addingTimeInterval(Double($0)), value: $0 < 450 ? 150 : 172) }
        let density = SessionFigures.heart_density(samples)
        #expect(density.max { $0.weight < $1.weight }?.x == 150)
    }

    @Test("La précision GPS se lisse à coût borné sans déplacer le maximum")
    func accuracyPeak() {
        let values: [Double] = (0..<30_000).map { (index: Int) -> Double in
            if index % 10 == 0 { return 12 }
            return 4 + Double(index % 7) * 0.1
        }
        let density = SessionFigures.accuracy_density(values)
        #expect(density.count == 81)
        let peak = density.max { $0.weight < $1.weight }?.x ?? 0
        #expect((3.5...5.2).contains(peak))
        // L'aire d'une densité vaut 1.
        let step = density[1].x - density[0].x
        #expect(abs(density.reduce(0) { $0 + $1.weight * step } - 1) < 0.05)
    }

    @Test("L'énergie cumulée retrouve le total, coupures comprises")
    func energyTotals() {
        // 10 kcal/min pendant 20 min, coupure de 5 min, puis 10 min.
        var intervals: [EnergyInterval] = []
        for index in 0..<400 where index < 240 || index >= 280 {
            let begin = Self.start.addingTimeInterval(Double(index) * 5)
            intervals.append(EnergyInterval(start: begin, end: begin.addingTimeInterval(5), kilocalories: 10.0 / 12))
        }
        let energy = SessionFigures.energy(intervals)
        #expect(abs((energy.total.last?.value ?? 0) - 300) < 0.001)
        #expect(energy.rate.allSatisfy { abs($0.value - 10) < 0.001 })
        #expect(Set(energy.rate.map(\.block)).count == 2)
        #expect(Set(energy.total.map(\.id)).count == energy.total.count)
        #expect(energy.total.count <= 260)
    }

    @Test("Plusieurs heures de mesures restent légères à dessiner")
    func longSession() {
        var session = Self.session(seconds: 28_800)
        session.gpsPoints = (0..<28_800).map { (second: Int) -> GPSSample in
            let t = Double(second)
            let latitude = 48.85 + sin(t / 900) * 0.02, longitude = 2.35 + cos(t / 700) * 0.03
            return GPSSample(timestamp: Self.start.addingTimeInterval(t), latitude: latitude, longitude: longitude,
                             altitude: 40 + 20 * sin(t / 1_500), horizontalAccuracy: 5, speedMs: 3)
        }
        let clock = ContinuousClock()
        var figures: SessionFigures?
        let elapsed = clock.measure { figures = SessionFigures(session) }
        #expect(elapsed < .seconds(8))
        let drawn = figures?[.heart].time.reduce(0) { $0 + $1.points.count } ?? 0
        #expect((900...2_000).contains(drawn))
        #expect((figures?.geometry?.lines.reduce(0) { $0 + $1.coordinates.count } ?? 0) <= 4_010)
        print("IW_FIGURES_8H \(elapsed)")
    }
}

@Suite("Géométrie d'affichage du parcours")
struct RouteGeometryTests {
    private let start = Date(timeIntervalSince1970: 1_760_000_000)

    private func track(_ count: Int) -> [GPSSample] {
        (0..<count).map { GPSSample(timestamp: start.addingTimeInterval(Double($0)), latitude: 48.85 + Double($0) * 0.00003,
                                    longitude: 2.35, altitude: 40, horizontalAccuracy: 5, speedMs: 3.3) }
    }

    @Test("Deux portions consécutives se touchent")
    func portions() throws {
        let geometry = try #require(RouteGeometry(points: track(600), activityTypeName: "Course en extérieur"))
        let first = geometry.portions(from: start, to: start.addingTimeInterval(300))
        let second = geometry.portions(from: start.addingTimeInterval(300), to: start.addingTimeInterval(599))
        let end = try #require(first.last?.last), begin = try #require(second.first?.first)
        #expect(end.latitude == begin.latitude)
        #expect(geometry.portions(from: start.addingTimeInterval(900), to: start.addingTimeInterval(1_000)).isEmpty)
    }

    @Test("Une silhouette se dessine sans horodatage")
    func shape() throws {
        let shape = RouteShape(points: track(600), activityTypeName: "Course en extérieur")
        let geometry = try #require(RouteGeometry(shape: shape))
        #expect(!geometry.hasTimes)
        #expect(geometry.portions(from: start, to: start.addingTimeInterval(300)).isEmpty)
        #expect(geometry.position(at: start) == nil)
        #expect(RouteGeometry(shape: RouteShape(lines: [])) == nil)
    }

    @Test("Position au plus proche d'un instant")
    func position() throws {
        let points = track(600)
        let geometry = try #require(RouteGeometry(points: points, activityTypeName: "Course en extérieur"))
        let found = try #require(geometry.position(at: start.addingTimeInterval(120.4)))
        #expect(abs(found.latitude - points[120].latitude) < 0.0001)
        #expect(geometry.position(at: start.addingTimeInterval(1_200)) == nil)
    }
}
