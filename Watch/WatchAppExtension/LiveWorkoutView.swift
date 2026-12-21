import SwiftUI
import MapKit
import iWorkoutShared

/// Écran de course en temps réel (IW-01-C01) : 4 pages paginées — Course,
/// Performance, Navigation, Commandes — alimentées par le moteur local aux
/// fréquences réelles d'acquisition des capteurs. Les valeurs indisponibles
/// affichent « — » ; chiffres monospacés et zones tactiles confortables.
struct LiveWorkoutView: View {
    @Environment(WorkoutEngine.self) private var engine
    /// Confirmation explicite avant l'arrêt de la séance.
    @State private var confirm_stop = false

    var body: some View {
        Group {
            if is_terminal_state {
                finished_view
            } else {
                live_pages
            }
        }
        .navigationTitle("Course")
    }

    private var is_terminal_state: Bool {
        var result = false
        if engine.state == .completed || engine.state == .interrupted {
            result = true
        }
        if case .error = engine.state {
            result = true
        }
        return result
    }

    // MARK: - Pages

    private var live_pages: some View {
        TabView {
            course_page
                .tabItem { Label("Course", systemImage: "figure.run") }
            performance_page
                .tabItem { Label("Performance", systemImage: "gauge.with.dots.needle.67percent") }
            navigation_page
                .tabItem { Label("Navigation", systemImage: "map") }
            commands_page
                .tabItem { Label("Commandes", systemImage: "pause.circle") }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
    }

    // PAGE 1 — Course : chrono, distance, allure lissée, cardio (zone), allure moyenne.

    private var course_page: some View {
        VStack(spacing: 10) {
            chrono
            Text(distance_string)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
            HStack(spacing: 8) {
                metric_tile(label: "Allure", value: current_pace_string, systemImage: "speedometer")
                metric_tile(label: "Moy.", value: avg_pace_string, systemImage: "gauge.with.dots.needle.50percent")
            }
            heart_rate_tile
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    /// Chronomètre actif en grands caractères + indicateur de pause.
    private var chrono: some View {
        HStack(spacing: 6) {
            Image(systemName: "timer")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
            Text(Formatters.duration_string(seconds: engine.liveMetrics.elapsedActiveSeconds))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
            if engine.liveMetrics.isPaused {
                Image(systemName: "pause.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.yellow)
            }
        }
    }

    private var distance_string: String {
        Formatters.distance_string(meters: engine.liveMetrics.distanceMeters)
    }

    /// Allure instantanée lissée (fenêtre glissante du moteur), « — » si indisponible.
    private var current_pace_string: String {
        var result = "—"
        if let pace = engine.liveMetrics.currentPaceSecPerKm {
            result = Formatters.pace_string(sec_per_km: pace)
        }
        return result
    }

    private var avg_pace_string: String {
        var result = "—"
        if let pace = engine.liveMetrics.avgPaceSecPerKm {
            result = Formatters.pace_string(sec_per_km: pace)
        }
        return result
    }

    /// Tuile cardio avec couleur de la zone courante.
    private var heart_rate_tile: some View {
        var zoneColor: Color = .secondary
        if let zoneIndex = engine.liveMetrics.zoneIndex {
            zoneColor = zone_color(zoneIndex)
        }
        var bpmText = "—"
        if let bpm = engine.liveMetrics.heartRateBpm {
            bpmText = Formatters.number_string(bpm, decimals: 0)
        }
        return VStack(spacing: 2) {
            Label("Cardio", systemImage: "heart.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(bpmText)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(zoneColor)
        }
        .frame(maxWidth: .infinity)
        .padding(6)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // PAGE 2 — Performance : puissance, cadence, calories actives, dénivelé.

    private var performance_page: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                metric_tile(label: "Puissance", value: power_string, systemImage: "bolt")
                metric_tile(label: "Cadence", value: cadence_string, systemImage: "shoeprints.fill")
            }
            HStack(spacing: 8) {
                metric_tile(label: "Calories", value: calories_string, systemImage: "flame.fill")
                metric_tile(label: "Dénivelé", value: elevation_string, systemImage: "mountain.2.fill")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private var power_string: String {
        var result = "—"
        if let watts = engine.liveMetrics.powerWatts {
            result = Formatters.number_string(watts, decimals: 0) + " W"
        }
        return result
    }

    private var cadence_string: String {
        var result = "—"
        if let cadence = engine.liveMetrics.cadenceSpm {
            result = Formatters.number_string(cadence, decimals: 0) + " ppm"
        }
        return result
    }

    /// Calories actives HealthKit cumulées depuis le début de la séance.
    private var calories_string: String {
        var result = "—"
        if let kcal = engine.liveMetrics.activeEnergyKcal {
            result = Formatters.number_string(kcal, decimals: 0) + " kcal"
        }
        return result
    }

    /// Dénivelé positif cumulé (deadband 2 m, cohérent avec ElevationAnalyzer).
    private var elevation_string: String {
        var result = "—"
        if let meters = engine.liveMetrics.elevationGainMeters {
            result = "+" + Formatters.number_string(meters, decimals: 0) + " m"
        }
        return result
    }

    // PAGE 3 — Navigation : carte + tracé, boussole (fiabilité), vent/météo.

    private var navigation_page: some View {
        VStack(spacing: 8) {
            TrackMapView(points: engine.currentSession?.gpsPoints ?? [], showUserMarker: true)
                .frame(height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            if network_offline {
                Label("Sans réseau : tracé local sans fond de carte", systemImage: "wifi.slash")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                compass_dial
                VStack(alignment: .leading, spacing: 2) {
                    heading_line
                    weather_line
                }
                Spacer()
            }
        }
        .padding(.horizontal)
    }

    /// Chemin réseau insatisfait : le fond de carte peut être absent (tracé local seul).
    private var network_offline: Bool {
        engine.liveMetrics.networkAvailable == false
    }

    /// Vent et météo si une observation est disponible, « — » sinon.
    @ViewBuilder
    private var weather_line: some View {
        if let weather = engine.liveMetrics.latestWeather {
            wind_label(weather)
        } else {
            Label("Météo —", systemImage: "cloud")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    /// Rose des vents : cercle (pointillé si cap incertain), flèche du cap, flèche du vent.
    private var compass_dial: some View {
        var dash: [CGFloat] = [2]
        if heading_reliable {
            dash = []
        }
        var headingColor: Color = .gray
        if heading_reliable {
            headingColor = .green
        }
        return ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: dash))
            if let heading = engine.liveMetrics.headingDegrees {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 16))
                    .rotationEffect(.degrees(heading))
                    .foregroundStyle(headingColor)
            }
            // Flèche de vent : uniquement si la direction est réellement fournie.
            if let weather = engine.liveMetrics.latestWeather, let travelDegrees = weather.travelDirectionDegrees {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(travelDegrees))
                    .foregroundStyle(.blue)
            }
        }
        .frame(width: 42, height: 42)
    }

    private var heading_reliable: Bool {
        engine.liveMetrics.headingReliable
    }

    /// Ligne de cap : valeur angulaire + point cardinal, préfixe « ≈ » si incertain.
    private var heading_line: some View {
        var text = "Cap —"
        if let heading = engine.liveMetrics.headingDegrees {
            var prefix = "≈"
            if heading_reliable {
                prefix = ""
            }
            text = "\(prefix)\(Int(heading.rounded()))° \(WindMath.cardinal_name(heading))"
        }
        var color: Color = .secondary
        if heading_reliable {
            color = .primary
        }
        return Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
    }

    /// Ligne vent : vitesse + ancienneté de l'observation (jamais présentée comme actuelle).
    private func wind_label(_ weather: WeatherSnapshot) -> some View {
        let now = Date()
        let ageLabel = WeatherPresentation.age_label(fetched_at: weather.fetchedAt, now: now)
        var speedText = "--"
        if let windSpeedMs = weather.windSpeedMs {
            let speedKmh = WindMath.kmh(from_ms: windSpeedMs)
            speedText = Formatters.number_string(speedKmh, decimals: 0)
        }
        var color: Color = .secondary
        if WeatherPresentation.is_fresh(fetched_at: weather.fetchedAt, now: now) {
            color = .primary
        }
        return Label("\(speedText) km/h · \(ageLabel)", systemImage: weather.symbolName)
            .font(.system(size: 10))
            .foregroundStyle(color)
    }

    // PAGE 4 — Commandes : pause/reprise, arrêt avec confirmation.

    private var commands_page: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            if engine.state == .running {
                control_button(symbol: "pause.circle.fill", tint: .primary, label: "Pause") {
                    engine.pause_session()
                }
            }
            if engine.state == .paused {
                control_button(symbol: "play.circle.fill", tint: .green, label: "Reprendre") {
                    engine.resume_session()
                }
            }
            stop_section
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    /// Arrêt avec confirmation explicite (pas d'arrêt accidentel au glissement de page).
    @ViewBuilder
    private var stop_section: some View {
        if confirm_stop {
            VStack(spacing: 8) {
                Text("Arrêter la séance ?")
                    .font(.footnote.bold())
                HStack(spacing: 10) {
                    Button {
                        confirm_stop = false
                        Task {
                            await engine.end_session()
                        }
                    } label: {
                        Label("Confirmer", systemImage: "stop.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    Button {
                        confirm_stop = false
                    } label: {
                        Text("Annuler")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        } else {
            control_button(symbol: "stop.circle.fill", tint: .red, label: "Arrêter") {
                confirm_stop = true
            }
        }
    }

    /// Commande tactile confortable : icône 44 pt + libellé, pleine largeur.
    private func control_button(symbol: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 44))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tuiles partagées

    private func metric_tile(label: String, value: String, systemImage: String) -> some View {
        VStack(spacing: 2) {
            Label(label, systemImage: systemImage)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(6)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func zone_color(_ index: Int) -> Color {
        var result: Color = .gray
        if index == 1 {
            result = .blue
        } else if index == 2 {
            result = .green
        } else if index == 3 {
            result = .yellow
        } else if index == 4 {
            result = .orange
        } else if index == 5 {
            result = .red
        }
        return result
    }

    // MARK: - Vue terminale

    private var finished_view: some View {
        VStack(spacing: 10) {
            Spacer()
            if case .error(let message) = engine.state {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 34))
                    .foregroundStyle(.red)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.green)
                Text("Séance terminée")
                    .font(.headline)
            }
            if let session = engine.lastCompletedSession {
                HStack(spacing: 12) {
                    finished_stat(label: "Distance", value: Formatters.distance_string(meters: session.distanceMeters))
                    finished_stat(label: "Durée", value: Formatters.duration_string(seconds: session.activeDuration))
                    finished_stat(label: "Allure", value: Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm))
                }
            }
            Spacer()
            // Le retour remet le moteur à l'état idle : l'écran d'accueil reprend.
            Button("Retour") {
                engine.reset()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func finished_stat(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }
}

#if CAN_PREVIEW
#Preview {
    let engine = WorkoutEngine(settings: AppSettings())
    return NavigationStack {
        LiveWorkoutView().environment(engine)
    }
}
#endif
