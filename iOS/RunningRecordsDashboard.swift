import SwiftUI
import iWorkoutShared

private enum RecordScope: String, CaseIterable {
    case all = "Toutes les courses"
    case races = "Compétitions"
    case training = "Entraînements"
    case outside = "Extérieur"
    case inside = "Intérieur / tapis"

    func includes(_ effort: RunningEffort) -> Bool {
        switch self {
        case .all: true
        case .races: effort.intent == .race
        case .training: effort.intent != nil && effort.intent != .race
        case .outside: effort.setting == .outdoor
        case .inside: effort.setting == .indoor
        }
    }
}

private struct RunningRecordBook: Sendable {
    let standings: [RunningLeaderboard]

    static func make(_ digests: [SessionDigest], scope: RecordScope) async -> Self {
        let selected = digests.flatMap(\.efforts).filter(scope.includes)
        let groups = Dictionary(grouping: selected, by: \.target)
        let targets = SessionRecords.standardDistancesMeters.map(RunningEffort.Target.meters)
            + SessionRecords.standardDurationsSeconds.map(RunningEffort.Target.seconds)
        return Self(standings: targets.map { RunningLeaderboard(target: $0, efforts: groups[$0] ?? []) })
    }
}

struct RunningRecordsDashboard: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var byDuration = false
    @State private var showAll = false
    @State private var scope = RecordScope.all
    @State private var book: RunningRecordBook?

    private var center: DigestCenter { model.digests }
    private var preparing: Bool { center.phase.isLoading || center.isWorking || book == nil }

    var body: some View {
        SectionCard(title: tr("Mes records"), systemImage: "trophy.fill", tint: IWTheme.metricPace,
                    headerAccessibilityID: "records.header") {
            Menu {
                Picker(tr("Filtre des records"), selection: $scope) {
                    ForEach(RecordScope.allCases, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) }
                }
            } label: {
                Label(tr(stored: scope.rawValue), systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: IWTheme.touchTarget)
            }
            Picker(tr("Type de record"), selection: $byDuration) {
                Text(tr("Distances")).tag(false)
                Text(tr("Durées")).tag(true)
            }.pickerStyle(.segmented)
            if let book {
                recordRows(book)
            } else {
                RowsSkeleton(rows: 6, label: tr("Lecture des records"))
            }
            if center.isWorking {
                ProgressView(value: Double(center.done), total: Double(max(1, center.total))) {
                    Text(tr(grouped: "Analyse des séances · \(center.done) sur \(center.total)")).font(IWTheme.label())
                }
            }
            if center.unreadable > 0 {
                LoadFailureNote(message: center.unreadable == 1 ? tr("Une séance n’a pas pu être relue. Santé est inaccessible quand l’iPhone est verrouillé.") : tr("\(center.unreadable) séances n’ont pas pu être relues. Santé est inaccessible quand l’iPhone est verrouillé.")) {
                    center.resume()
                }
            }
            DisclosureGroup(tr("Comment lire mes records ?")) {
                Text(tr("Temps écoulé, pauses intérieures comprises. Chaque activité apporte au plus un résultat par défi. Les bornes sont interpolées sur les mesures de distance ou le GPS. Sans franchissement mesuré, une activité dépassant la cible de 0 à 0,2 % peut fournir une borne haute. Les sprints dépendent particulièrement de la fréquence des mesures. Les filtres retiennent les activités dont le type ou le lieu est renseigné. Résultats non homologués."))
                    .font(.footnote).foregroundStyle(IWTheme.textSecondary)
            }.font(.subheadline)
        }
        .task(id: "\(scope.rawValue)-\(center.revision)") {
            guard !center.phase.isLoading else { return }
            let source = center.runs, scope = self.scope
            let result = await Task.detached(priority: .userInitiated) { await RunningRecordBook.make(source, scope: scope) }.value
            if !Task.isCancelled { book = result }
        }
        RaceProjectionsCard()
    }

    @ViewBuilder private func recordRows(_ book: RunningRecordBook) -> some View {
        let main: Set<Double> = [1_000, 5_000, 10_000, 15_000, 21_097.5, 42_195]
        let boards = book.standings.filter { item in
            switch item.target {
            case .meters(let d): !byDuration && (showAll || main.contains(d))
            case .seconds: byDuration
            }
        }
        ForEach(boards) { board in
            if let winner = board.ranked.first {
                NavigationLink {
                    RunningLeaderboardView(board: board)
                } label: {
                    RunningResultRow(title: board.target.label, value: winner.result(model.settings.unitSystem),
                                     caption: winner.summary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("record.\(board.target.label)")
            } else if !preparing {
                LabeledContent(board.target.label, value: tr("Sans résultat"))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("record.\(board.target.label)")
                    .font(.subheadline).foregroundStyle(IWTheme.textSecondary)
            }
        }
        if !byDuration {
            Button(showAll ? tr("Distances principales") : tr("Voir les 20 distances")) { showAll.toggle() }
                .font(.subheadline.weight(.semibold))
        }
    }
}

extension RunningEffort {
    func result(_ units: iWorkoutShared.UnitSystem) -> String {
        if target.isDistance { return Formatters.duration_string(seconds: seconds) }
        return units == .imperial ? Formatters.distance_string_imperial(meters: meters)
            : "\(Formatters.number_string(meters / 1000, decimals: 3)) km"
    }
    var summary: String {
        let date = sessionDate.formatted(.dateTime.locale(.app).day().month(.abbreviated).year())
        return source == .summary ? tr("\(date) · séance entière") : date
    }
}

struct RunningResultRow: View {
    let title: String
    let value: String
    let caption: String
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(caption).font(.caption).foregroundStyle(IWTheme.textSecondary)
            }
            Spacer(minLength: 0)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(IWTheme.metricPace)
                .layoutPriority(1)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct RunningLeaderboardView: View {
    @Environment(PhoneAppModel.self) private var model
    let board: RunningLeaderboard
    @State private var list = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                if let winner = board.ranked.first {
                    SectionCard(title: tr("Record personnel"), systemImage: "trophy.fill", tint: IWTheme.metricPace) {
                        NavigationLink {
                            RunningEffortDetails(effort: winner)
                        } label: {
                            RunningResultRow(title: winner.summary, value: winner.result(model.settings.unitSystem),
                                             caption: tr("Voir le segment et la séance"))
                        }.buttonStyle(.plain)
                        if let previous = board.history.dropFirst().first {
                            MetricRow(tr("Ancien record"), value: previous.result(model.settings.unitSystem))
                            MetricRow(tr("Gain"), value: improvement(winner.score - previous.score))
                                .foregroundStyle(IWTheme.metricPace)
                        }
                    }
                }
                Picker(tr("Classement"), selection: $list) {
                    Text("Top 10").tag(0)
                    Text(tr("Historique")).tag(1)
                    Text(tr("Par année")).tag(2)
                }.pickerStyle(.segmented)
                let items = list == 0 ? Array(board.ranked.prefix(10)) : list == 1 ? board.history : board.annual
                LazyVStack(spacing: 12) {
                    ForEach(items) { effort in
                        NavigationLink {
                            RunningEffortDetails(effort: effort)
                        } label: {
                            RunningResultRow(title: effort.summary, value: effort.result(model.settings.unitSystem),
                                             caption: Formatters.pace_string(sec_per_km: effort.pace, unitSystem: model.settings.unitSystem))
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }.padding()
        }.screen_background().navigationTitle(board.target.label)
    }

    private func improvement(_ value: Double) -> String {
        if board.target.isDistance {
            return value < 1 ? "\(Formatters.number_string(value, decimals: 2)) s" : Formatters.duration_string(seconds: value)
        }
        return model.settings.unitSystem == .imperial ? "\(Formatters.number_string(value / 0.3048, decimals: 0)) ft"
            : "\(Formatters.number_string(value, decimals: 0)) m"
    }
}

private struct SegmentSummary: Sendable {
    let geometry: RouteGeometry?

    static func compute(_ effort: RunningEffort, source: RunningSession) -> Self {
        Self(geometry: RouteGeometry(points: source.gpsPoints.filter { $0.timestamp >= effort.start && $0.timestamp <= effort.end },
                                     activityTypeName: source.activityTypeName))
    }
}

struct RunningEffortDetails: View {
    @Environment(PhoneAppModel.self) private var model
    let effort: RunningEffort
    @State private var data: SegmentSummary?
    @State private var loading = true
    @State private var colorMode = TrackColorMode.none

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                SectionCard(title: effort.target.label, systemImage: "stopwatch") {
                    Text(effort.result(model.settings.unitSystem)).font(.largeTitle.bold().monospacedDigit())
                        .foregroundStyle(IWTheme.metricPace)
                    Text(effort.start.text(date: .long, time: .standard))
                    MetricRow(tr("Allure moyenne"), value: Formatters.pace_string(sec_per_km: effort.pace, unitSystem: model.settings.unitSystem))
                    MetricRow(tr("Début dans la séance"), value: Formatters.duration_string(seconds: effort.start.timeIntervalSince(effort.sessionDate)))
                    MetricRow(tr("Fin dans la séance"), value: Formatters.duration_string(seconds: effort.end.timeIntervalSince(effort.sessionDate)))
                    if let intent = effort.intent { MetricRow(tr("Type"), value: intent.label) }
                    MetricRow(tr("Lieu"), value: tr(stored: effort.setting.rawValue))
                    MetricRow(tr("Source"), value: tr(stored: effort.source.rawValue))
                    if effort.source == .summary {
                        Text(tr("Seule la séance entière est connue. Le temps affiché est une borne haute."))
                            .font(.footnote).foregroundStyle(IWTheme.textSecondary)
                    }
                }
                if let geometry = data?.geometry {
                    RoutePreview(geometry: geometry, splits: [], colorMode: $colorMode, compact: true)
                } else if loading {
                    ChartSkeleton(height: RoutePreview.mapHeight, label: tr("Lecture du segment"))
                } else if data == nil {
                    LoadFailureNote(message: tr("Le tracé de cette séance n’a pas pu être relu."))
                }
                SectionCard(title: tr("Données du segment"), systemImage: "waveform.path.ecg") {
                    if let mean = effort.context?.meanHeart { MetricRow(tr("FC moyenne"), value: "\(Formatters.number_string(mean, decimals: 0)) bpm") }
                    if let maximum = effort.context?.maxHeart { MetricRow(tr("FC maximale"), value: "\(Formatters.number_string(maximum, decimals: 0)) bpm") }
                    if let gain = effort.context?.ascent { MetricRow(tr("Dénivelé positif"), value: elevation(gain)) }
                    if let loss = effort.context?.descent { MetricRow(tr("Dénivelé négatif"), value: elevation(loss)) }
                    if effort.context?.meanHeart == nil {
                        UnavailableNote(message: tr("Fréquence cardiaque absente ou trop partielle sur ce segment."), systemImage: "heart.slash")
                    }
                    if effort.context?.ascent == nil {
                        UnavailableNote(message: tr("Pas d’altitude exploitable sur ce segment."), systemImage: "mountain.2")
                    }
                    if let origin {
                        NavigationLink {
                            SessionDetailIOSView(session: origin)
                        } label: {
                            Label(tr("Ouvrir la séance d’origine"), systemImage: "figure.run").frame(minHeight: IWTheme.touchTarget)
                        }
                    }
                }
            }.padding()
        }
        .navigationTitle(tr("Performance"))
        .navigationBarTitleDisplayMode(.inline)
        .screen_background()
        .task(id: effort.id) {
            if let summary = origin, let source = await model.full_session(summary) {
                let effort = self.effort
                let result = await Task.detached(priority: .userInitiated) { SegmentSummary.compute(effort, source: source) }.value
                if !Task.isCancelled { data = result }
            }
            if !Task.isCancelled { loading = false }
        }
    }

    private var origin: RunningSession? { model.statistics_sessions.first { $0.id == effort.sessionID } }

    private func elevation(_ meters: Double) -> String {
        model.settings.unitSystem == .imperial ? "\(Formatters.number_string(meters / 0.3048, decimals: 0)) ft"
            : "\(Formatters.number_string(meters, decimals: 0)) m"
    }
}
