import SwiftUI
import iWorkoutShared

/// Comparaison de deux séances : métriques principales côte à côte et
/// superposition des splits kilométriques. Les analyses proviennent des
/// sidecars persistés (calculés au premier accès).
struct SessionComparisonView: View {
    let sessions: [RunningSession]
    @Environment(PhoneAppModel.self) private var model

    @State private var firstID: UUID?
    @State private var secondID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                pickers
                if let first = selected_session(firstID), let second = selected_session(secondID) {
                    if first.distanceMeters != second.distanceMeters {
                        distance_warning(first, second)
                    }
                    comparison_grid(first, second)
                    splits_comparison(first, second)
                } else {
                    UnavailableNote(message: "Choisis deux séances à comparer.", systemImage: "arrow.left.arrow.right")
                }
            }
            .padding(.horizontal, IWTheme.marginH)
            .padding(.vertical, IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("Comparaison")
        // Tab bar masquée sur le détail (IW-UI-01-C01) ; retour natif conservé.
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            initialize_selection()
        }
    }

    // MARK: - Sélection

    private var pickers: some View {
        VStack(spacing: 8) {
            session_picker(label: "Séance A", selection: $firstID)
            session_picker(label: "Séance B", selection: $secondID)
        }
    }

    private func session_picker(label: String, selection: Binding<UUID?>) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.weight(.medium))
            Picker(label, selection: selection) {
                Text("--").tag(UUID?.none)
                ForEach(sessions) { session in
                    Text(picker_title(session)).tag(Optional(session.id))
                }
            }
            .labelsHidden()
        }
    }

    /// Libellé du menu : date + distance.
    private func picker_title(_ session: RunningSession) -> String {
        "\(Self.pickerDateFormatter.string(from: session.startDate)) · \(Formatters.distance_string(meters: session.distanceMeters))"
    }

    private static let pickerDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM yyyy · HH:mm"
        return formatter
    }()

    private func initialize_selection() {
        if firstID == nil, sessions.count >= 1 {
            firstID = sessions[0].id
        }
        if secondID == nil, sessions.count >= 2 {
            secondID = sessions[1].id
        }
    }

    private func selected_session(_ id: UUID?) -> RunningSession? {
        var result: RunningSession?
        if let id {
            for session in sessions {
                if session.id == id {
                    result = session
                    break
                }
            }
        }
        return result
    }

    private func distance_warning(_ first: RunningSession, _ second: RunningSession) -> some View {
        Text("Distances différentes : les comparaisons d'allure restent valables, les temps totaux ne sont pas directement comparables.")
            .font(IWTheme.label())
            .foregroundStyle(IWTheme.metricPace)
    }

    // MARK: - Métriques côte à côte

    private func comparison_grid(_ first: RunningSession, _ second: RunningSession) -> some View {
        SectionCard(title: "Métriques", systemImage: "rectangle.split.2x1", tint: IWTheme.accent) {
            let unitSystem = model.settings.unitSystem
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("")
                    Text(title_of(first)).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary)
                    Text(title_of(second)).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary)
                }
                Divider().overlay(IWTheme.separator)
                comparison_row("Distance", distance_label(first), distance_label(second))
                comparison_row("Temps actif", Formatters.duration_string(seconds: first.activeDuration), Formatters.duration_string(seconds: second.activeDuration))
                comparison_row("Allure moy.", Formatters.pace_string(sec_per_km: first.avgPaceSecPerKm, unitSystem: unitSystem), Formatters.pace_string(sec_per_km: second.avgPaceSecPerKm, unitSystem: unitSystem))
                comparison_row("Vitesse moy.", Formatters.speed_string(kmh: first.avgSpeedKmh, unitSystem: unitSystem), Formatters.speed_string(kmh: second.avgSpeedKmh, unitSystem: unitSystem))
                comparison_row("FC moyenne", bpm_label(first.avgHeartRate), bpm_label(second.avgHeartRate))
                comparison_row("FC max", bpm_label(first.maxHeartRate), bpm_label(second.maxHeartRate))
                comparison_row("Calories", kcal_label(first.activeEnergyKcal), kcal_label(second.activeEnergyKcal))
                comparison_row("Cadence moy.", spm_label(first.avgCadence), spm_label(second.avgCadence))
                comparison_row("Pas", steps_label(first.totalSteps), steps_label(second.totalSteps))
                comparison_row("D+ positif", elevation_label(first), elevation_label(second))
                comparison_row("TRIMP", trimp_label(first), trimp_label(second))
                comparison_row("Dérive FC", drift_label(first), drift_label(second))
                comparison_row("Découplage", decoupling_label(first), decoupling_label(second))
                comparison_row("Régularité", consistency_label(first), consistency_label(second))
            }
            .font(IWTheme.label())
            .monospacedDigit()
        }
    }

    private func title_of(_ session: RunningSession) -> String {
        Self.pickerDateFormatter.string(from: session.startDate)
    }

    private func comparison_row(_ title: String, _ a: String, _ b: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(IWTheme.textSecondary)
            Text(a)
                .foregroundStyle(IWTheme.textPrimary)
            Text(b)
                .foregroundStyle(IWTheme.textPrimary)
        }
    }

    // MARK: - Splits côte à côte

    private func splits_comparison(_ first: RunningSession, _ second: RunningSession) -> some View {
        SectionCard(title: "Splits kilométriques", systemImage: "tablecells", tint: IWTheme.metricPace) {
            let splitsA = model.analysis(for: first).kilometerSplits
            let splitsB = model.analysis(for: second).kilometerSplits
            if splitsA.isEmpty && splitsB.isEmpty {
                UnavailableNote(message: "Splits indisponibles pour ces séances.", systemImage: "tablecells")
            } else {
                let maxIndex = max(splitsA.count, splitsB.count)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("km")
                        Text("A").gridColumnAlignment(.center)
                        Text("B").gridColumnAlignment(.center)
                        Text("Écart (B−A)").gridColumnAlignment(.center)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IWTheme.textSecondary)
                    Divider().overlay(IWTheme.separator)
                    ForEach(0..<maxIndex, id: \.self) { index in
                        split_row(index: index, splitsA: splitsA, splitsB: splitsB)
                    }
                }
                .font(IWTheme.label())
                .monospacedDigit()
            }
        }
    }

    private func split_row(index: Int, splitsA: [SessionSplit], splitsB: [SessionSplit]) -> some View {
        let splitA = split_at(index: index, splits: splitsA)
        let splitB = split_at(index: index, splits: splitsB)
        let paceA = splitA?.paceSecPerKm
        let paceB = splitB?.paceSecPerKm
        var delta = "--"
        if let paceA, let paceB {
            let difference = paceB - paceA
            var sign = ""
            if difference > 0 {
                sign = "+"
            }
            delta = "\(sign)\(Int(difference.rounded())) s/km"
        }
        return GridRow {
            Text("\(index + 1)")
            Text(Formatters.pace_string(sec_per_km: paceA, unitSystem: model.settings.unitSystem)).gridColumnAlignment(.center)
            Text(Formatters.pace_string(sec_per_km: paceB, unitSystem: model.settings.unitSystem)).gridColumnAlignment(.center)
            Text(delta).gridColumnAlignment(.center)
        }
    }

    private func split_at(index: Int, splits: [SessionSplit]) -> SessionSplit? {
        var result: SessionSplit?
        for split in splits {
            if split.index == index + 1 {
                result = split
                break
            }
        }
        return result
    }

    // MARK: - Formats locaux

    private func distance_label(_ session: RunningSession) -> String {
        if model.settings.unitSystem == .imperial {
            return Formatters.distance_string_imperial(meters: session.distanceMeters)
        }
        return Formatters.distance_string(meters: session.distanceMeters)
    }

    private func bpm_label(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) bpm"
        }
        return result
    }

    private func kcal_label(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) kcal"
        }
        return result
    }

    private func spm_label(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded())) spm"
        }
        return result
    }

    private func steps_label(_ value: Double?) -> String {
        var result = "--"
        if let value {
            result = "\(Int(value.rounded()))"
        }
        return result
    }

    private func elevation_label(_ session: RunningSession) -> String {
        let elevation = model.analysis(for: session).elevation
        if let elevation {
            return "+\(Int(elevation.positiveElevationM.rounded())) m"
        }
        return "--"
    }

    private func trimp_label(_ session: RunningSession) -> String {
        let trimp = model.analysis(for: session).trimp
        if let trimp {
            return Formatters.number_string(trimp.totalTrimp, decimals: 0)
        }
        return "--"
    }

    private func drift_label(_ session: RunningSession) -> String {
        let drift = model.analysis(for: session).drift
        if let drift {
            return SignedPercentFormat.string(drift.heartRateDriftPercent)
        }
        return "--"
    }

    private func decoupling_label(_ session: RunningSession) -> String {
        let drift = model.analysis(for: session).drift
        if let drift, let decoupling = drift.decouplingPercent {
            return SignedPercentFormat.string(decoupling)
        }
        return "--"
    }

    private func consistency_label(_ session: RunningSession) -> String {
        let performance = model.analysis(for: session).performance
        if let performance, let consistency = performance.consistencyScore {
            return "\(Formatters.number_string(consistency, decimals: 0)) / 100"
        }
        return "--"
    }
}
