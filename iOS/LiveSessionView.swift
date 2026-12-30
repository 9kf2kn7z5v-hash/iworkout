import SwiftUI
import MapKit
import iWorkoutShared

/// Écran de suivi live (IW-UI-01) : séance en cours sur l'Apple Watch
/// (instantanés ~5 s). L'iPhone ne démarre pas de séance : l'enregistrement
/// se fait sur la montre ; cet écran suit, contrôle et affiche les métriques.
struct LiveSessionView: View {
    @Environment(PhoneAppModel.self) private var model

    @State private var course: CoursePlan?
    @State private var confirmsStop = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                if let snapshot = model.liveSnapshot, snapshot.state != "ended" {
                    if sport(snapshot).isOutdoor, let place = place(snapshot) {
                        LiveMap(place: place, trail: model.liveTrail, symbol: sport(snapshot).symbol)
                            .overlay(alignment: .topLeading) { status(snapshot).padding(10) }
                    } else {
                        status(snapshot)
                        if sport(snapshot).isOutdoor {
                            UnavailableNote(message: tr("La carte apparaîtra dès que la montre aura une position."), systemImage: "location.slash")
                        }
                    }
                    main_card(snapshot)
                    if let live = snapshot.strength { StrengthLiveCard(live: live, isPaused: snapshot.isPaused) }
                    controls(snapshot)
                    effort_card(snapshot)
                    if sport(snapshot).isRun, let course { LiveCourseCard(plan: course, snapshot: snapshot) }
                    footer(snapshot)
                } else {
                    ended_note
                }
            }
            .padding(IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(tr("Suivi live"))
        .task { course = await Task.detached { CourseStorage.active()?.plan }.value }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(ActiveCourse.key))) { _ in
            course = CourseStorage.active()?.plan
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
    }

    /// Séance terminée ou instantané disparu : note compacte sans valeur inventée.
    private var ended_note: some View {
        UnavailableNote(message: tr("Aucune séance en cours. Démarre-la sur l’Apple Watch : elle s’affichera ici, avec la carte et les commandes."), systemImage: "figure.run.circle")
    }

    // MARK: - État

    private func sport(_ snapshot: LiveSessionSnapshot) -> WorkoutSport { snapshot.sport ?? .run }

    private func place(_ snapshot: LiveSessionSnapshot) -> CLLocationCoordinate2D? {
        guard let latitude = snapshot.latitude, let longitude = snapshot.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private func status(_ snapshot: LiveSessionSnapshot) -> some View {
        Label(snapshot.isPaused ? tr("En pause") : sport(snapshot).title,
              systemImage: snapshot.isPaused ? "pause.circle.fill" : "record.circle.fill")
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(snapshot.isPaused ? Color(red: 0.66, green: 0.36, blue: 0) : Color(red: 0.78, green: 0.12, blue: 0.16), in: Capsule())
            .accessibilityIdentifier("live-status")
    }

    // MARK: - Mesures

    /// Le temps d'abord, puis la distance et l'allure : ce qu'on lit d'un coup d'œil.
    private func main_card(_ snapshot: LiveSessionSnapshot) -> some View {
        let unit = model.settings.unitSystem
        return VStack(spacing: 12) {
            VStack(spacing: 0) {
                LiveClock(snapshot: snapshot)
                caption(tr("Temps"))
            }
            if sport(snapshot).hasDistance {
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    figure(tr("Distance"), distance_string(snapshot.distanceMeters), size: 28)
                    figure(tr("Allure"), Formatters.pace_string(sec_per_km: snapshot.currentPaceSecPerKm, unitSystem: unit), size: 28)
                }
                HStack(spacing: 6) {
                    Text(tr("Allure moyenne")).foregroundStyle(IWTheme.textSecondary)
                    Text(Formatters.pace_string(sec_per_km: snapshot.avgPaceSecPerKm, unitSystem: unit))
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                }
                .font(.subheadline).accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    /// L'effort : cœur et zone, puis cadence et puissance quand le sport les mesure.
    private func effort_card(_ snapshot: LiveSessionSnapshot) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                figure(tr("Fréquence cardiaque"), whole(snapshot.heartRateBpm, "bpm"), size: 24, tint: IWTheme.metricHeartRate)
                figure(zone_name(snapshot.zoneIndex), snapshot.zoneIndex.map { tr("Zone \($0)") } ?? "--", size: 24)
            }
            if sport(snapshot).hasDistance {
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    figure(tr("Cadence"), whole(snapshot.cadenceSpm, tr("pas/min")), size: 20)
                    if sport(snapshot).isRun { figure(tr("Puissance"), whole(snapshot.powerWatts, "W"), size: 20) }
                }
            }
        }
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    private func figure(_ title: String, _ value: String, size: CGFloat, tint: Color = IWTheme.textPrimary) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: size, weight: .semibold, design: IWTheme.numbers)).monospacedDigit()
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            caption(title)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(IWTheme.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    // MARK: - Commandes (pause/reprise/arrêt envoyées à la montre)

    private func controls(_ snapshot: LiveSessionSnapshot) -> some View {
        HStack(spacing: IWTheme.cardSpacing) {
            Button {
                if snapshot.isPaused {
                    model.send_command(.resume)
                } else {
                    model.send_command(.pause)
                }
            } label: {
                Label(pause_resume_title(snapshot), systemImage: pause_resume_icon(snapshot))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
            }
            .buttonStyle(.bordered)
            .tint(IWTheme.accent)
            Button(role: .destructive) {
                confirmsStop = true
            } label: {
                Label(tr("Arrêter"), systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
            }
            .iw_prominent()
            .tint(.red)
            .accessibilityIdentifier("live-stop")
            // Un contact involontaire, téléphone en main, mettrait fin à la séance de la montre.
            .confirmationDialog(tr("Terminer la séance ?"), isPresented: $confirmsStop, titleVisibility: .visible) {
                Button(tr("Terminer et enregistrer"), role: .destructive) { model.send_command(.stop) }
                Button(tr("Annuler"), role: .cancel) {}
            } message: { Text(tr("La montre arrête la séance et l’enregistre.")) }
        }
    }

    private func pause_resume_title(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return tr("Reprendre")
        }
        return tr("Pause")
    }

    private func pause_resume_icon(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "play.fill"
        }
        return "pause.fill"
    }

    // MARK: - Pied de page

    /// Température, batteries et fraîcheur des données : utiles, mais pas pendant l'effort.
    private func footer(_ snapshot: LiveSessionSnapshot) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 16) {
                if sport(snapshot).isOutdoor, let value = snapshot.temperatureCelsius {
                    Label(whole(value, "°C"), systemImage: "thermometer.medium").accessibilityLabel(tr("Température ") + whole(value, "°C"))
                }
                if let value = snapshot.watchBatteryPercent {
                    Label(whole(value, "%"), systemImage: "applewatch").accessibilityLabel(tr("Batterie de la montre ") + whole(value, "%"))
                }
                if UIDevice.current.batteryLevel >= 0 {
                    let value = whole(Double(UIDevice.current.batteryLevel) * 100, "%")
                    Label(value, systemImage: "iphone").accessibilityLabel(tr("Batterie de l’iPhone ") + value)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(tr(grouped: "Reçu de la montre il y a \(max(0, Int(context.date.timeIntervalSince(snapshot.timestamp)))) s"))
            }
        }
        .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Formats

    private func distance_string(_ meters: Double) -> String {
        model.settings.unitSystem == .imperial ? Formatters.distance_string_imperial(meters: meters) : Formatters.number_string(meters / 1_000, decimals: 2) + " km"
    }

    private func whole(_ value: Double?, _ unit: String) -> String {
        value.map { Formatters.number_string($0, decimals: 0) + " " + unit } ?? "--"
    }

    private func zone_name(_ index: Int?) -> String {
        let zones = model.settings.heartRateZones.zones
        guard let index, zones.indices.contains(index - 1) else { return tr("Zone cardiaque") }
        return zones[index - 1].name
    }
}

/// Chronomètre entre deux réceptions. Sans nouvelle de la montre depuis 15 s, il s'arrête au lieu d'inventer.
private struct LiveClock: View {
    let snapshot: LiveSessionSnapshot

    var body: some View {
        TimelineView(.periodic(from: snapshot.timestamp, by: 1)) { context in
            let since = snapshot.isPaused ? 0 : min(15, max(0, context.date.timeIntervalSince(snapshot.timestamp)))
            Text(Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds + since))
                .font(.system(size: 52, weight: .semibold, design: IWTheme.numbers)).monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

/// Position actuelle et tracé reçu. La carte suit la position tant qu'on ne la déplace pas.
private struct LiveMap: View {
    let place: CLLocationCoordinate2D
    let trail: [[LiveSessionSnapshot]]
    let symbol: String
    @Environment(\.colorScheme) private var scheme
    @State private var camera: MapCameraPosition
    @State private var follows = true

    init(place: CLLocationCoordinate2D, trail: [[LiveSessionSnapshot]], symbol: String) {
        self.place = place
        self.trail = trail
        self.symbol = symbol
        _camera = State(initialValue: Self.around(place))
    }

    /// Un tracé de carte ne suit pas le mode sombre : sa couleur est fixée ici.
    private var tint: Color {
        Color(UIColor(IWTheme.accent).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)))
    }

    private static func around(_ place: CLLocationCoordinate2D) -> MapCameraPosition {
        .region(MKCoordinateRegion(center: place, latitudinalMeters: 700, longitudinalMeters: 700))
    }

    var body: some View {
        Map(position: $camera) {
            ForEach(Array(trail.enumerated()), id: \.offset) { _, part in
                MapPolyline(coordinates: part.compactMap { point in
                    guard let latitude = point.latitude, let longitude = point.longitude else { return nil }
                    return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                })
                .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            Annotation(tr("Position"), coordinate: place) {
                Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(IWTheme.onAccent)
                    .frame(width: 34, height: 34).background(IWTheme.accent, in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).shadow(color: .black.opacity(0.3), radius: 3)
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if !follows {
                Button { follows = true; withAnimation { camera = Self.around(place) } } label: {
                    Image(systemName: "location.fill").font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                }
                .padding(10).accessibilityLabel(tr("Recentrer la carte"))
            }
        }
        .onChange(of: camera.positionedByUser) { _, moved in if moved { follows = false } }
        .onChange(of: [place.latitude, place.longitude]) {
            if follows { withAnimation(.linear(duration: 1)) { camera = Self.around(place) } }
        }
        .accessibilityIdentifier("live-map")
    }
}

#if CAN_PREVIEW
#Preview {
    let model = PhoneAppModel()
    return NavigationStack {
        LiveSessionView()
    }
    .environment(model)
}
#endif
