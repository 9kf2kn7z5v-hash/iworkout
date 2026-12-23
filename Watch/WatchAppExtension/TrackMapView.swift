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

    var body: some View {
        Map(initialPosition: initial_camera_position) {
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
        .allowsHitTesting(false)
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

#if CAN_PREVIEW
#Preview {
    TrackMapView(points: [])
}
#endif
