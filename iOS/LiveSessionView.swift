import SwiftUI
import MapKit
import iWorkoutShared

/// Écran de suivi live (IW-UI-01) : séance en cours sur l'Apple Watch
/// (instantanés ~5 s). L'iPhone ne démarre pas de séance : l'enregistrement
/// se fait sur la montre ; cet écran suit, contrôle et affiche les métriques.
struct LiveSessionView: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.cardSpacing) {
                if let snapshot = model.liveSnapshot, snapshot.state != "ended" {
                    state_banner(snapshot)
                    main_metrics_grid(snapshot)
                    secondary_metrics_grid(snapshot)
                    controls(snapshot)
                    live_map(snapshot)
                    sync_status(snapshot)
                } else {
                    ended_note
                }
            }
            .padding(IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("Suivi live")
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
    }

    /// Séance terminée ou instantané disparu : note compacte sans valeur inventée.
    private var ended_note: some View {
        UnavailableNote(message: "Aucune séance active sur la montre.", systemImage: "figure.run.circle")
    }

    // MARK: - État

    private func state_banner(_ snapshot: LiveSessionSnapshot) -> some View {
        let title = banner_title(snapshot)
        let icon = banner_icon(snapshot)
        let tint = banner_tint(snapshot)
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(title)
                .font(IWTheme.labelMedium())
                .foregroundStyle(IWTheme.textPrimary)
            Spacer()
            Text("Suivi depuis l'Apple Watch")
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
        .padding(IWTheme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
    }

    private func banner_title(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "Séance en pause"
        }
        return "Séance en cours"
    }

    private func banner_icon(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "pause.circle.fill"
        }
        return "record.circle.fill"
    }

    private func banner_tint(_ snapshot: LiveSessionSnapshot) -> Color {
        if snapshot.isPaused {
            return IWTheme.metricPace
        }
        return IWTheme.metricHeartRate
    }

    // MARK: - Métriques principales

    /// Trois grandes métriques : distance, allure courante, fréquence cardiaque.
    private func main_metrics_grid(_ snapshot: LiveSessionSnapshot) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: IWTheme.cardSpacing), count: 3), spacing: IWTheme.cardSpacing) {
            big_metric("Distance", value: distance_string(snapshot.distanceMeters), icon: "map", tint: IWTheme.metricDistance)
            big_metric("Allure", value: Formatters.pace_string(sec_per_km: snapshot.currentPaceSecPerKm, unitSystem: model.settings.unitSystem), icon: "speedometer", tint: IWTheme.metricPace)
            big_metric("FC", value: heart_rate_string(snapshot.heartRateBpm), icon: "heart.fill", tint: IWTheme.metricHeartRate)
        }
    }

    private func big_metric(_ title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .foregroundStyle(IWTheme.textPrimary)
            Text(title)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, IWTheme.cardPadding)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
    }

    /// Métriques secondaires : temps, allures/vitesses moyennes, zone, cadence,
    /// pas, puissance, température, batteries.
    private func secondary_metrics_grid(_ snapshot: LiveSessionSnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: IWTheme.cardSpacing)], spacing: IWTheme.cardSpacing) {
            metric_cell("Temps actif", Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds))
            metric_cell("Allure moy.", Formatters.pace_string(sec_per_km: snapshot.avgPaceSecPerKm, unitSystem: model.settings.unitSystem))
            metric_cell("Vitesse", speed_string(current_speed_kmh(snapshot)))
            metric_cell("Vitesse moy.", speed_string(avg_speed_kmh(snapshot)))
            metric_cell("Zone", zone_label(snapshot.zoneIndex))
            metric_cell("Cadence", cadence_string(snapshot.cadenceSpm))
            metric_cell("Pas", steps_string(snapshot.totalSteps))
            metric_cell("Puissance", watts_string(snapshot.powerWatts))
            metric_cell("Température", temperature_string(snapshot.temperatureCelsius))
            metric_cell("Batterie montre", battery_string(snapshot.watchBatteryPercent))
            metric_cell("Batterie iPhone", phone_battery_string())
        }
    }

    private func metric_cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(IWTheme.label())
                .foregroundStyle(IWTheme.textSecondary)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(IWTheme.textPrimary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IWTheme.surface, in: RoundedRectangle(cornerRadius: 12))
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
                model.send_command(.stop)
            } label: {
                Label("Arrêter", systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
    }

    private func pause_resume_title(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "Reprendre"
        }
        return "Pause"
    }

    private func pause_resume_icon(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return "play.fill"
        }
        return "pause.fill"
    }

    // MARK: - Position et synchronisation

    private func live_map(_ snapshot: LiveSessionSnapshot) -> some View {
        Group {
            if let latitude = snapshot.latitude, let longitude = snapshot.longitude {
                let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                let region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 800, longitudinalMeters: 800)
                Map(initialPosition: .region(region)) {
                    Marker("Position", systemImage: "figure.run", coordinate: coordinate)
                        .tint(IWTheme.accent)
                }
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: IWTheme.cardCornerRadius))
            }
        }
    }

    private func sync_status(_ snapshot: LiveSessionSnapshot) -> some View {
        let ageSeconds = max(0, Date().timeIntervalSince(snapshot.timestamp))
        return HStack(spacing: 10) {
            Image(systemName: "antenna.radiowaves.left.and.right")
            Text("Dernier instantané : il y a \(Int(ageSeconds.rounded())) s (~5 s)")
            Spacer()
            if snapshot.isPaused {
                Text("Horloge active suspendue")
                    .foregroundStyle(IWTheme.metricPace)
            }
        }
        .font(IWTheme.label())
        .foregroundStyle(IWTheme.textSecondary)
    }

    // MARK: - Formats locaux

    private func distance_string(_ meters: Double) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: meters)
        }
        return Formatters.distance_string(meters: meters)
    }

    /// Vitesse instantanée dérivée de l'allure lissée (speed = 3600 / pace).
    private func current_speed_kmh(_ snapshot: LiveSessionSnapshot) -> Double? {
        if let pace = snapshot.currentPaceSecPerKm, pace > 0 {
            return 3600.0 / pace
        }
        return nil
    }

    private func avg_speed_kmh(_ snapshot: LiveSessionSnapshot) -> Double? {
        if let pace = snapshot.avgPaceSecPerKm, pace > 0 {
            return 3600.0 / pace
        }
        return nil
    }

    private func speed_string(_ kmh: Double?) -> String {
        Formatters.speed_string(kmh: kmh, unitSystem: model.settings.unitSystem)
    }

    private func heart_rate_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0))"
        }
        return result
    }

    private func zone_label(_ index: Int?) -> String {
        var result = "--"
        if let index {
            let zones = model.settings.heartRateZones.zones
            if index >= 1 && index <= zones.count {
                result = "Z\(index) \(zones[index - 1].name)"
            }
        }
        return result
    }

    private func cadence_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) spm"
        }
        return result
    }

    private func steps_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0))"
        }
        return result
    }

    private func watts_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) W"
        }
        return result
    }

    private func temperature_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0))°C"
        }
        return result
    }

    private func battery_string(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Formatters.number_string(value, decimals: 0)) %"
        }
        return result
    }

    /// Batterie de l'iPhone (nil tant que le système ne la fournit pas).
    private func phone_battery_string() -> String {
        let level = UIDevice.current.batteryLevel
        if level >= 0 {
            return "\(Int((level * 100).rounded())) %"
        }
        return "--"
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
