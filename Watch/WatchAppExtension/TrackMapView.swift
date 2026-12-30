import SwiftUI
import MapKit
import iWorkoutShared

/// Carte du tracé GPS : polyline verte + marqueur de position optionnel.
/// Sur watchOS 10+, MapPolyline est natif ; la caméra est cadrée sur le tracé
/// si une région est fournie, sinon position automatique (utilisateur).
struct TrackMapView: View {
    let points: [GPSSample]
    var showUserMarker = false
    var region: MKCoordinateRegion?
    var course: CoursePlan? = nil
    var elapsed: Double = 0
    /// Caméra pilotée de l'extérieur ; sans elle, la carte se cadre une fois sur `region`.
    var camera: Binding<MapCameraPosition>? = nil

    var body: some View {
        Group {
            if let camera { Map(position: camera) { content } } else { Map(initialPosition: initial_camera_position) { content } }
        }
        .allowsHitTesting(false)
    }

    @MapContentBuilder private var content: some MapContent {
        if let course, !course.pins.isEmpty {
            MapPolyline(coordinates: course.pins.map(\.coordinate)).stroke(.blue, lineWidth: 3)
            if let ghost = course.coordinate(at: course.position(at: elapsed)) {
                Annotation(tr("Cible"), coordinate: ghost) {
                    Image(systemName: "figure.run.circle.fill").foregroundStyle(.orange, .black)
                }
            }
        }
        ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
            MapPolyline(coordinates: track.map(\.coordinate))
                .stroke(.green, lineWidth: 3)
        }
        if showUserMarker, let last = points.last {
            Annotation("", coordinate: last.coordinate) {
                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(.green, .black)
            }
        }
    }

    /// Caméra initiale : cadrée sur le tracé si une région est fournie, sinon automatique.
    private var initial_camera_position: MapCameraPosition {
        var result: MapCameraPosition = .automatic
        if let region {
            result = .region(region)
        }
        return result
    }

    private var tracks: [[GPSSample]] {
        GPSMath.display_segments(points, maxSpeed: 12)
    }
}

/// Carte de la séance en cours. Vue à part : les nouvelles positions ne redessinent qu'elle, et le tracé n'est
/// repris que toutes les cinq secondes. Le recalculer à chaque mesure occupait la montre pendant les longues sorties.
struct RunMapPage: View {
    @Environment(WorkoutEngine.self) private var engine
    let course: CoursePlan?
    @State private var points: [GPSSample] = []
    @State private var camera = MapCameraPosition.automatic
    @State private var elapsed = 0.0

    var body: some View {
        TrackMapView(points: points, showUserMarker: true, course: course, elapsed: elapsed, camera: $camera)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) { WayBackBadge() }
            .task {
                points = engine.currentSession?.gpsPoints ?? []
                // Cadrée à chaque ouverture de la page, sur tout le parcours déjà couru.
                if let region = GPSMath.bounding_region(points: points) { camera = .region(region) }
                while !Task.isCancelled {
                    let fresh = engine.currentSession?.gpsPoints ?? []
                    if fresh.count != points.count { points = fresh }
                    elapsed = engine.liveMetrics.elapsedActiveSeconds
                    try? await Task.sleep(for: .seconds(points.isEmpty ? 1 : 5))
                }
            }
    }
}

#if CAN_PREVIEW
#Preview {
    TrackMapView(points: [])
}
#endif
