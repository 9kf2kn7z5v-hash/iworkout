import Foundation
import Testing
import iWorkoutShared

@Suite("Tracé envoyé dans Santé")
struct HealthRouteTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(_ second: Double, latitude: Double = 48.85, accuracy: Double = 5, speed: Double = 3, vertical: Double? = 4) -> GPSSample {
        GPSSample(timestamp: start + second, latitude: latitude, longitude: 2.35, altitude: 40, horizontalAccuracy: accuracy, speedMs: speed, verticalAccuracy: vertical)
    }

    @Test("Points dans l'ordre, sans doublon, dans les bornes de la séance, mesures inchangées")
    func ordered() {
        var session = RunningSession(id: UUID(), startDate: start, endDate: start + 100, sourceDevice: "test")
        session.gpsPoints = [point(20, latitude: 48.86), point(10), point(10), point(-5), point(101), point(30, latitude: 120), point(40, accuracy: -1), point(100)]
        let route = HealthRoute.locations(session)
        #expect(route.map { $0.timestamp.timeIntervalSince(start) } == [10, 20, 100])
        #expect(route[1].coordinate.latitude == 48.86)
        #expect(route[0].altitude == 40)
        #expect(route[0].speed == 3)
    }

    @Test("Une vitesse ou une altitude inconnue reste inconnue")
    func unknown() throws {
        var session = RunningSession(id: UUID(), startDate: start, endDate: start + 100, sourceDevice: "test")
        session.gpsPoints = [point(1, speed: -1, vertical: nil)]
        let location = try #require(HealthRoute.locations(session).first)
        #expect(location.speed < 0)
        #expect(location.verticalAccuracy < 0)
    }
}
