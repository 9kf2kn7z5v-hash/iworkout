import SwiftUI
import Charts
import iWorkoutShared

/// Tendances d’entraînement basées uniquement sur les séances HealthKit/iWorkout disponibles.
struct TrendsDashboardView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var load: TrainingLoadTrend?
    @State private var detail = false

    private var sessions: [RunningSession] { model.statistics_sessions }
    private var monthlyDistance: [(date: Date, meters: Double)] {
        let calendar = Calendar.current
        let now = Date()
        return (0..<12).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: calendar.date(from: calendar.dateComponents([.year, .month], from: now))!) else { return nil }
            let next = calendar.date(byAdding: .month, value: 1, to: date) ?? date
            let meters = sessions.filter { $0.startDate >= date && $0.startDate < next }.reduce(0) { $0 + $1.distanceMeters }
            return (date, meters)
        }
    }

    private var currentMonthMeters: Double { monthlyDistance.last?.meters ?? 0 }
    private var rollingYearMeters: Double { monthlyDistance.reduce(0) { $0 + $1.meters } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section_title("Condition physique")
                    condition_card
                    load_ratio_card
                    section_title("Objectifs")
                    empty_goals_card
                    section_title("Puissance de course à pied")
                    critical_power_card
                    NavigationLink {
                        TwelveMonthTrendsView(months: monthlyDistance)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("12 derniers mois").font(.title3.bold())
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                Spacer()
                            }
                            monthly_card
                        }
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    SectionCard(title: "Charge d’entraînement", systemImage: "flame.fill", tint: IWTheme.accent) {
                        load_chart
                    }
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .screen_background()
            .navigationTitle("Tendances")
            .task { await model.refresh_statistics_catalog() }
            .task(id: model.statistics_revision) {
                let source = sessions
                let settings = model.settings
                let result = await Task.detached(priority: .userInitiated) {
                    TrainingLoadTrend.compute(sessions: source, settings: settings, endingAt: Date())
                }.value
                if !Task.isCancelled { load = result }
            }
        }
    }

    private var condition_card: some View {
        SectionCard(title: "Condition physique", systemImage: "chart.line.uptrend.xyaxis", tint: IWTheme.accent) {
            HStack {
                load_value("Charge 7 j", load?.points.last?.acute)
                Spacer()
                load_value("Charge 42 j", load?.points.last?.chronic)
                Spacer()
                load_value("Écart", load.map { ($0.points.last?.chronic ?? 0) - ($0.points.last?.acute ?? 0) })
            }
            if let load, !load.points.isEmpty {
                Chart(load.points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("7 jours", point.acute))
                        .foregroundStyle(IWTheme.accent).lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Date", point.date), y: .value("42 jours", point.chronic))
                        .foregroundStyle(IWTheme.metricDistance.opacity(0.75)).lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartLegend(position: .bottom)
                .frame(height: 155)
                Text("Charges lissées à partir du TRIMP disponible, fenêtre 7/42 jours.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView("Chargement des séances…").frame(maxWidth: .infinity, minHeight: 140)
            }
        }
    }

    private var load_ratio_card: some View {
        SectionCard(title: "Rapport de charge d’entraînement", systemImage: "waveform.path.ecg", tint: IWTheme.accent) {
            let acute = load?.points.last?.acute ?? 0
            let chronic = load?.points.last?.chronic ?? 0
            let ratio = chronic > 0 ? acute / chronic : nil
            if let ratio {
                HStack {
                    Text(Formatters.number_string(ratio, decimals: 2)).font(.title3.bold()).foregroundStyle(IWTheme.accent)
                    ProgressView(value: min(1, ratio / 1.5)).tint(ratio < 0.8 ? .blue : (ratio <= 1.3 ? .green : .red))
                    Text(ratio < 0.8 ? "Faible" : (ratio <= 1.3 ? "Modérée" : "Élevée")).font(.caption.bold())
                }
                Text("Charge aiguë 7 j / charge chronique 42 j. Indicateur descriptif, sans seuil de blessure.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Pas assez de séances avec fréquence cardiaque pour calculer la charge.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var empty_goals_card: some View {
        SectionCard(title: "Objectifs", systemImage: "target", tint: IWTheme.accent) {
            Label("Les objectifs d’entraînement ne sont pas encore configurables.", systemImage: "plus.circle")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var critical_power_card: some View {
        let values = sessions.compactMap(\.maxPower).filter { $0.isFinite && $0 > 0 }
        return SectionCard(title: "Puissance de course à pied", systemImage: "bolt.fill", tint: IWTheme.metricPower) {
            if let value = values.max() {
                LabeledContent("Puissance maximale observée", value: "\(Formatters.number_string(value, decimals: 0)) W")
                Text("Ce maximum n’est pas une puissance critique : celle-ci nécessite un modèle multi-durées.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Aucune donnée de puissance HealthKit disponible.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var monthly_card: some View {
        SectionCard(title: "Course à pied", systemImage: "figure.run", tint: IWTheme.accent) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text(distance(rollingYearMeters)).font(.title2.bold()).foregroundStyle(.secondary)
                    Text("12 derniers mois").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text(distance(currentMonthMeters)).font(.title2.bold()).foregroundStyle(IWTheme.accent)
                    Text("Ce mois-ci").font(.caption).foregroundStyle(IWTheme.accent)
                }
            }
            Chart(Array(monthlyDistance.enumerated()), id: \.offset) { index, item in
                BarMark(x: .value("Mois", index), y: .value("Distance", item.meters / 1000))
                    .foregroundStyle(index == monthlyDistance.count - 1 ? IWTheme.accent : IWTheme.textSecondary.opacity(0.65))
                    .cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: Array(0..<monthlyDistance.count)) { value in
                    AxisValueLabel {
                        if let index = value.as(Int.self), monthlyDistance.indices.contains(index) {
                            Text(monthlyDistance[index].date, format: .dateTime.month(.narrow))
                        }
                    }
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
        }
    }

    @ViewBuilder private var load_chart: some View {
        if let load {
            Chart(load.points) { point in
                LineMark(x: .value("Date", point.date), y: .value("Charge", point.chronic))
                    .foregroundStyle(IWTheme.textSecondary.opacity(0.6))
                LineMark(x: .value("Date", point.date), y: .value("Charge", point.acute))
                    .foregroundStyle(IWTheme.accent).lineStyle(StrokeStyle(lineWidth: 2.5))
            }.frame(height: 210)
        } else { ProgressView().frame(maxWidth: .infinity, minHeight: 150) }
    }

    private func section_title(_ title: String) -> some View { Text(title).font(.title3.bold()) }
    private func load_value(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value.map { Formatters.number_string($0, decimals: 0) } ?? "—").font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func distance(_ meters: Double) -> String { Formatters.distance_string(meters: meters) }
}

private struct TwelveMonthTrendsView: View {
    let months: [(date: Date, meters: Double)]
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(Array(months.enumerated()), id: \.offset) { index, item in
                    SectionCard(title: "Course à pied", systemImage: "figure.run", tint: IWTheme.accent) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(Formatters.distance_string(meters: months.reduce(0) { $0 + $1.meters }))
                                .font(.title2.bold()).foregroundStyle(.secondary)
                            Spacer()
                            Text(Formatters.distance_string(meters: item.meters))
                                .font(.title2.bold()).foregroundStyle(IWTheme.accent)
                            Text(item.date, format: .dateTime.month(.wide)).font(.caption).foregroundStyle(.secondary)
                        }
                        Chart(Array(months.enumerated()), id: \.offset) { position, month in
                            BarMark(x: .value("Mois", position), y: .value("Distance", month.meters / 1000))
                                .foregroundStyle(position == index ? IWTheme.accent : IWTheme.textSecondary.opacity(0.65))
                                .cornerRadius(5)
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 140)
                    }
                }
            }
            .padding(IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle("12 derniers mois")
        .navigationBarTitleDisplayMode(.inline)
    }
}
