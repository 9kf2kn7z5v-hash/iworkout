import MapKit
import SwiftUI
import iWorkoutShared

/// Carte de guidage, ouverte par un double tap pendant une séance en extérieur : les rues autour
/// de soi, la flèche d'orientation de watchOS et le tracé qu'on vient de parcourir.
///
/// La carte tourne avec le regard. La couronne règle le zoom, un nouveau double tap referme.
/// Elle n'existe que pendant qu'elle est affichée : fermée, elle ne coûte rien à la batterie.
struct GuideMap: View {
    let course: CoursePlan?
    let close: () -> Void
    @Environment(WorkoutEngine.self) private var engine
    @State private var position: MapCameraPosition
    /// Hauteur de vue en mètres : environ deux pâtés de maisons autour de soi au départ.
    @State private var distance = 450.0
    /// Rotation actuelle de la carte, pour que la flèche reste juste même si la carte tarde à tourner.
    @State private var mapHeading = 0.0
    @FocusState private var hasCrown: Bool

    /// Environ deux kilomètres, un point tous les 5 m au plus : assez pour reconnaître son chemin.
    private static let recentPoints = 400

    init(last: GPSSample?, course: CoursePlan?, close: @escaping () -> Void) {
        self.course = course
        self.close = close
        // En attendant la première position du système, la dernière de la séance.
        let start = last.map { MapCameraPosition.camera(MapCamera(centerCoordinate: $0.coordinate, distance: 450)) } ?? .automatic
        _position = State(initialValue: .userLocation(followsHeading: true, fallback: start))
    }

    var body: some View {
        Map(position: $position, bounds: MapCameraBounds(minimumDistance: distance * 0.98, maximumDistance: distance), interactionModes: []) {
            if let course, !course.pins.isEmpty {
                MapPolyline(coordinates: course.pins.map(\.coordinate)).stroke(.blue, lineWidth: 5)
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                MapPolyline(coordinates: track.map(\.coordinate))
                    .stroke(WatchTheme.lime, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            UserAnnotation { _ in HeadingArrow(engine: engine, mapHeading: mapHeading) }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .continuous) { mapHeading = $0.camera.heading }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .overlay { Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(count: 2, perform: close) }
        .overlay(alignment: .bottom) { WayBackBadge() }
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).frame(width: 32, height: 32)
                    .background(.black.opacity(0.65), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.leading, 6).padding(.top, 4).ignoresSafeArea()
            .accessibilityLabel(tr("Fermer la carte")).accessibilityIdentifier("guide-map-close")
        }
        .background(.black)
        .focusable()
        .focused($hasCrown)
        .digitalCrownRotation($distance, from: 200, through: 2_000, by: 25, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear { hasCrown = true }
        #if DEBUG
        .task {
            guard ProcessInfo.processInfo.arguments.contains("--map-zoom-out") else { return }
            try? await Task.sleep(for: .seconds(3))
            distance = 1_500
        }
        #endif
        .accessibilityIdentifier("guide-map")
    }

    private var tracks: [[GPSSample]] {
        GPSMath.display_segments(Array((engine.currentSession?.gpsPoints ?? []).suffix(Self.recentPoints)), maxSpeed: 12)
    }
}

/// Position et orientation, dans le style de Plans : point bleu cerclé de blanc, flèche du côté où l'on regarde.
/// Vue à part : le cap change plusieurs fois par seconde et ne redessine qu'elle. Sans cap, le point reste seul.
private struct HeadingArrow: View {
    /// Passé en paramètre : une annotation de carte ne reçoit pas l'environnement de l'app.
    let engine: WorkoutEngine
    let mapHeading: Double

    var body: some View {
        let heading = engine.heading.headingDegrees
        ZStack {
            if let heading {
                Group {
                    Beam().fill(LinearGradient(colors: [.blue.opacity(0.6), .blue.opacity(0)], startPoint: .bottom, endPoint: .top))
                        .frame(width: 54, height: 46).offset(y: -23)
                    Image(systemName: "arrowtriangle.up.fill").font(.system(size: 15, weight: .black))
                        .foregroundStyle(.blue).shadow(color: .white, radius: 1).offset(y: -20)
                }
                .rotationEffect(.degrees(heading - mapHeading))
            }
            Circle().fill(.blue).padding(3).background(.white, in: Circle()).frame(width: 24, height: 24)
                .shadow(color: .black.opacity(0.4), radius: 2)
        }
        .frame(width: 96, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading.map { tr("Ta position, orientation \(Int($0)) degrés") } ?? tr("Ta position"))
    }

    private struct Beam: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.25))
                path.closeSubpath()
            }
        }
    }
}
