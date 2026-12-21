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
            if !coordinates.isEmpty {
                MapPolyline(coordinates: coordinates)
                    .stroke(.green, lineWidth: 3)
            }
            if showUserMarker, let last = points.last {
                Marker("Position", systemImage: "figure.run", coordinate: last.coordinate)
                    .tint(.green)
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

    private var coordinates: [CLLocationCoordinate2D] {
        points.map { $0.coordinate }
    }
}

#if CAN_PREVIEW
#Preview {
    TrackMapView(points: [])
}
#endif
