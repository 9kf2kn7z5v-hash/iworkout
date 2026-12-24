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
                        SportTrendsDetailView(sessions: sessions, workouts: model.healthWorkouts)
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
            .task {
                await model.refresh_statistics_catalog()
                await model.load_all_activity_history()
            }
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

private struct TrendWorkout: Sendable {
    let sport: String
    let date: Date
    let duration: Double
    let distance: Double?
}

private struct TrendBar: Identifiable {
    let bucket: String
    let series: String
    let value: Double
    var id: String { bucket + "|" + series }
}

private struct SportTrendsDetailView: View {
    enum Period: String, CaseIterable, Identifiable {
        case week = "Semaine", month = "Mois", year = "Année", rolling = "12 mois"
        var id: String { rawValue }
    }

    let sessions: [RunningSession]
    let workouts: [HealthWorkout]
    @State private var period: Period = .year
    @State private var selectedBucket: String?

    private var activities: [TrendWorkout] {
        var known = Set<String>()
        var result: [TrendWorkout] = []
        for session in sessions {
            if let healthID = session.healthKitUUID { known.insert(healthID) }
            if session.sourceDevice == HealthWorkoutImporter.sourceDevice { known.insert(session.id.uuidString) }
            result.append(TrendWorkout(sport: session.activityTypeName, date: session.startDate,
                                       duration: session.activeDuration, distance: session.distanceMeters > 0 ? session.distanceMeters : nil))
        }
        for workout in workouts where !known.contains(workout.id) {
            result.append(TrendWorkout(sport: workout.activityTypeName, date: workout.startDate,
                                       duration: workout.duration, distance: workout.distanceMeters))
        }
        return result
    }

    private var sports: [String] {
        Array(Set(activities.map(\.sport))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Période", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Text(period_subtitle).font(.subheadline).foregroundStyle(.secondary)
                if sports.isEmpty {
                    ContentUnavailableView("Aucune activité chargée", systemImage: "figure.run",
                                           description: Text("L’historique Santé est encore en cours de chargement ou ne contient pas de séances."))
                } else {
                    ForEach(sports, id: \.self) { sport in sport_card(sport) }
                }
            }
            .padding(IWTheme.cardPadding)
        }
        .screen_background()
        .navigationTitle(period == .rolling ? "12 derniers mois" : period.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: period) { selectedBucket = nil }
    }

    private var period_subtitle: String {
        let calendar = Calendar.current
        let now = Date()
        switch period {
        case .week: return "Cette semaine et la semaine précédente"
        case .month: return "Ce mois et le mois précédent"
        case .year: return "Depuis janvier · année en cours et année précédente"
        case .rolling:
            let month = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            return "12 mois jusqu’à ce mois-ci · comparaison avec les 12 mois précédents"
        }
    }

    @ViewBuilder private func sport_card(_ sport: String) -> some View {
        let values = bars(for: sport)
        let hasDistance = activities.contains { $0.sport == sport && ($0.distance ?? 0) > 0 }
        let unit = hasDistance ? "km" : "h"
        let selected = selectedBucket.flatMap { bucket in values.first { $0.bucket == bucket } }
        SectionCard(title: sport, systemImage: icon(for: sport), tint: IWTheme.accent) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                metric_block(selected?.value ?? values.filter { $0.series == comparisonNames.1 }.reduce(0) { $0 + $1.value },
                             selected?.bucket ?? comparisonNames.1, unit)
                Spacer()
                metric_block(values.filter { $0.series == comparisonNames.0 }.reduce(0) { $0 + $1.value }, comparisonNames.0, unit, accent: true)
            }
            Chart(values) { bar in
                BarMark(x: .value("Période", bar.bucket), y: .value(unit, bar.value), width: .ratio(0.7))
                    .position(by: .value("Année", bar.series))
                    .foregroundStyle(by: .value("Année", bar.series))
                    .cornerRadius(4)
            }
            .chartForegroundStyleScale([comparisonNames.0: IWTheme.accent, comparisonNames.1: IWTheme.textSecondary.opacity(0.65)])
            .chartLegend(position: .bottom)
            .chartXSelection(value: $selectedBucket)
            .chartXAxis { AxisMarks(values: .automatic) { AxisValueLabel().font(.caption2) } }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic) { AxisGridLine(); AxisValueLabel().font(.caption2) } }
            .frame(height: 190)
        }
    }

    private var comparisonNames: (String, String) {
        switch period {
        case .week: ("Cette semaine", "Semaine précédente")
        case .month: ("Ce mois", "Mois précédent")
        case .year: (String(Calendar.current.component(.year, from: Date())), String(Calendar.current.component(.year, from: Date()) - 1))
        case .rolling: ("12 derniers mois", "12 mois précédents")
        }
    }

    private func bars(for sport: String) -> [TrendBar] {
        let calendar = Calendar.current
        let now = Date()
        let all = activities.filter { $0.sport == sport }
        let hasDistance = all.contains { ($0.distance ?? 0) > 0 }
        func metric(_ item: TrendWorkout) -> Double { hasDistance ? (item.distance ?? 0) / 1000 : item.duration / 3600 }
        var result: [TrendBar] = []
        switch period {
        case .week, .month:
            let days = period == .week ? 7 : 31
            let start: Date
            let previousStart: Date
            if period == .week {
                start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
                previousStart = calendar.date(byAdding: .day, value: -7, to: start) ?? start
            } else {
                start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
                previousStart = calendar.date(byAdding: .month, value: -1, to: start) ?? start
            }
            let labels = period == .week ? (0..<7).map { offset in
                calendar.date(byAdding: .day, value: offset, to: start).map { $0.formatted(.dateTime.weekday(.narrow)) } ?? "\(offset+1)"
            } : (1...31).map(String.init)
            for i in 0..<days {
                let currentDay = calendar.date(byAdding: .day, value: i, to: start) ?? start
                let previousDay = calendar.date(byAdding: .day, value: i, to: previousStart) ?? previousStart
                let nextCurrent = calendar.date(byAdding: .day, value: 1, to: currentDay) ?? currentDay
                let nextPrevious = calendar.date(byAdding: .day, value: 1, to: previousDay) ?? previousDay
                result.append(TrendBar(bucket: labels[i], series: comparisonNames.0,
                                       value: all.filter { $0.date >= currentDay && $0.date < nextCurrent }.reduce(0) { $0 + metric($1) }))
                result.append(TrendBar(bucket: labels[i], series: comparisonNames.1,
                                       value: all.filter { $0.date >= previousDay && $0.date < nextPrevious }.reduce(0) { $0 + metric($1) }))
            }
        case .year, .rolling:
            let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            let currentYear = calendar.component(.year, from: now)
            for index in 0..<12 {
                let currentDate = period == .year
                    ? calendar.date(from: DateComponents(year: currentYear, month: index + 1, day: 1))!
                    : calendar.date(byAdding: .month, value: index - 11, to: monthStart)!
                let previousDate = period == .year
                    ? calendar.date(from: DateComponents(year: currentYear - 1, month: index + 1, day: 1))!
                    : calendar.date(byAdding: .year, value: -1, to: currentDate)!
                let nextCurrent = calendar.date(byAdding: .month, value: 1, to: currentDate)!
                let nextPrevious = calendar.date(byAdding: .month, value: 1, to: previousDate)!
                let label = currentDate.formatted(.dateTime.month(.narrow))
                result.append(TrendBar(bucket: label, series: comparisonNames.0,
                    value: all.filter { $0.date >= currentDate && $0.date < nextCurrent }.reduce(0) { $0 + metric($1) }))
                result.append(TrendBar(bucket: label, series: comparisonNames.1,
                    value: all.filter { $0.date >= previousDate && $0.date < nextPrevious }.reduce(0) { $0 + metric($1) }))
            }
        }
        return result
    }

    private func metric_block(_ value: Double, _ title: String, _ unit: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Formatters.number_string(value, decimals: value >= 100 ? 0 : 1) + " " + unit)
                .font(.title2.bold()).foregroundStyle(accent ? IWTheme.accent : .secondary)
            Text(title).font(.caption).foregroundStyle(accent ? IWTheme.accent : .secondary).lineLimit(1)
        }
    }

    private func icon(for sport: String) -> String {
        let value = sport.lowercased()
        if value.contains("marche") { return "figure.walk" }
        if value.contains("vélo") || value.contains("velo") || value.contains("cycl") { return "figure.outdoor.cycle" }
        if value.contains("renforcement") || value.contains("muscul") { return "dumbbell.fill" }
        if value.contains("natation") || value.contains("nage") { return "figure.pool.swim" }
        return "figure.run"
    }
}
