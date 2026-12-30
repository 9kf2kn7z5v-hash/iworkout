import SwiftUI
import Charts
import iWorkoutShared

/// Carte de l'accueil demandée depuis un widget.
@Observable @MainActor
final class HomeRouter {
    static let shared = HomeRouter()
    var target: HomeCard?
}

/// Signale que l'utilisateur fait défiler la page lui-même (iOS 18 et plus).
private struct NotesTouch: ViewModifier {
    @Binding var touched: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollPhaseChange { _, phase in if phase == .interacting { touched = true } }
        } else { content }
    }
}

/// Écran d'accueil : conditions du jour, forme, progression, séances récentes et bandeau live
/// quand une séance est en cours sur la montre.
struct HomeView: View {
    @Environment(PhoneAppModel.self) private var model
    /// Onglet sélectionné dans le TabView parent (« Voir tout l'historique »).
    @Binding var selectedTab: Int

    @State private var path: [HistoryEntry] = []
    @AppStorage("homeLayout") private var layout = HomeLayout()
    @State private var editsLayout = false
    @State private var router = HomeRouter.shared
    /// Changé pour revenir à la racine de l'accueil quand un widget demande une carte.
    @State private var root = UUID()
    @State private var opensSleep = false
    /// L'utilisateur fait défiler lui-même : la page ne se replace plus.
    @State private var isTouched = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: IWTheme.sectionSpacing) {
                    LiveBanner()
                    PreparationNote()
                    ForEach(layout.visible) { card in
                        Group { switch card {
                        case .conditions: LocalConditionsCard()
                        case .progress: ProgressionCard()
                        case .readiness: ReadinessCard()
                        case .sleep: SleepCard()
                        case .tools: ToolsCard()
                        case .fitness: FitnessCard()
                        case .observations: ObservationsCard(limit: 2)
                        case .level: level_card
                        case .load: load_card
                        case .favorites: if !model.favorites.items.isEmpty { favorites_card }
                        case .recent: recent_sessions_card
                        } }
                        .id(card)
                    }
                    Button { editsLayout = true } label: {
                        Label(tr("Personnaliser l’accueil"), systemImage: "rectangle.3.group").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
                    }
                    .accessibilityIdentifier("home-layout")
                }
                .padding(.horizontal, IWTheme.marginH)
                .padding(.vertical, IWTheme.cardPadding)
            }
            .modifier(NotesTouch(touched: $isTouched))
            .task(id: router.target) { await reach(reader) }
            }
            .screen_background()
            .navigationTitle(tr("Accueil"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { WorkoutTools(session: nil) } label: { Label(tr("Mes outils"), systemImage: "square.grid.2x2") }
                        .accessibilityIdentifier("home-tools")
                }
            }
            .navigationDestination(isPresented: $opensSleep) { SleepView() }
            .navigationDestination(for: HistoryEntry.self) { HistoryEntryDetail(entry: $0) }
            .sheet(isPresented: $editsLayout) { HomeLayoutEditor(layout: $layout) }
            .refreshable {
                async let local: Void = model.refresh_local(force: true)
                await model.refresh_statistics_catalog()
                await model.refresh_wellness(after: 0)
                await SleepCenter.shared.refresh(force: true)
                await local
            }
        }
        .id(root)
        .onChange(of: router.target, initial: true) { _, card in
            // Une fiche ouverte sur l'accueil cacherait la carte demandée.
            if card != nil { path = []; opensSleep = false; root = UUID() }
        }
    }

    /// Amène la carte demandée en haut de l'écran. Les cartes placées au-dessus se remplissent
    /// peu à peu : la position est reprise un court moment, sauf si l'utilisateur touche la page.
    private func reach(_ reader: ScrollViewProxy) async {
        guard let card = router.target else { return }
        isTouched = false
        guard layout.visible.contains(card) else {
            // Carte masquée dans « Mon accueil » : sa page s'ouvre à la place.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            opensSleep = card == .sleep
            router.target = nil
            return
        }
        for step in 0..<12 {
            try? await Task.sleep(for: .milliseconds(step == 0 ? 50 : 250))
            guard !Task.isCancelled else { return }
            if isTouched { break }
            reader.scrollTo(card, anchor: .top)
        }
        router.target = nil
    }

    // MARK: - Niveau et charge

    private var level_card: some View {
        AthleteCard(title: tr("Niveau et projection"), systemImage: "flag.checkered", tint: IWTheme.metricPower, guide: .projection, identifier: "home-level") {
            LevelPage()
        } content: {
            AthleteState(rows: 2, label: tr("Estimation du niveau")) { athlete in
                if let half = athlete.projections.first(where: { $0.target == 21_097.5 }), let index = athlete.profile.index {
                    MetricRow(tr("VO₂max efficace"), value: model.units.number(index, 1)).font(.subheadline)
                    MetricRow(tr("Semi-marathon, projection réaliste"), value: Formatters.duration_string(seconds: half.realistic)).font(.subheadline)
                } else if model.digests.isReading {
                    RowsSkeleton(rows: 2, label: tr("Estimation du niveau"))
                } else {
                    UnavailableNote(message: tr("Pas encore assez de sorties pour une projection."), systemImage: "flag", unlock: tr("trois sorties avec fréquence cardiaque en six semaines."))
                }
            }
        }
    }

    private var load_card: some View {
        AthleteCard(title: tr("Charge de la semaine"), systemImage: "scalemass", guide: .ratio, identifier: "home-load") {
            LoadPage()
        } content: {
            AthleteState(rows: 5, label: tr("Calcul de la charge")) { athlete in
                if let load = athlete.load.window(7)?.load {
                    let days = athlete.load.days, before = days.dropLast(7).suffix(7).reduce(0) { $0 + $1.load }
                    MetricRow(tr("7 derniers jours"), value: model.units.number(load), guide: .load).font(.subheadline)
                    if before > 0 { MetricRow(tr("7 jours d’avant"), value: "\(model.units.number(before)) (\((load / before - 1).formatted(.percent.locale(.app).precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))))").font(.subheadline) }
                    PeriodBarChart(bars: days.suffix(7).map { PeriodBar(date: $0.date, value: $0.load) }, unit: .day, tint: IWTheme.accent,
                                   format: { model.units.number($0) }, height: 120, identifier: "home-load-chart", showsMean: false)
                    if let day = athlete.load.today { MetricRow(tr("Forme"), value: model.units.number(day.form)).font(.subheadline) }
                } else { UnavailableNote(message: tr("Aucune charge cette semaine."), systemImage: "heart.slash") }
            }
        }
    }

    private func distance_label(_ meters: Double) -> String {
        Formatters.distance_string(meters: meters, unitSystem: model.settings.unitSystem)
    }

    // MARK: - Séances récentes

    /// Dernières activités, toutes sources confondues.
    private var recent_sessions_card: some View {
        let recent = Array(model.history_entries.prefix(3))
        return SectionCard(title: tr("Activités récentes"), systemImage: "clock.arrow.circlepath", tint: IWTheme.accent) {
            if recent.isEmpty {
                if model.sessions_loaded && !model.activities_is_loading {
                    UnavailableNote(message: tr("Aucune activité pour le moment."), systemImage: "figure.run",
                                    unlock: tr("enregistrer une séance avec la montre, ou autoriser iWorkout à lire tes entraînements dans l’app Santé."))
                } else {
                    RowsSkeleton(rows: 3, label: tr("Lecture des activités récentes"))
                }
            }
            VStack(spacing: 0) {
                ForEach(recent) { entry in
                    NavigationLink(value: entry) { recent_row(entry) }
                        .buttonStyle(IWCardPressStyle())
                    if entry.id != recent.last?.id { Divider() }
                }
            }
            Button {
                selectedTab = 1
            } label: {
                Label(tr("Voir tout l’historique"), systemImage: "list.bullet")
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.accent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: IWTheme.touchTarget)
            }
        }
    }

    private var favorites_card: some View {
        let entries = Array(model.favorite_entries.prefix(4))
        return SectionCard(title: tr("Favoris"), systemImage: "star.fill", tint: .yellow) {
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    NavigationLink(value: entry) { recent_row(entry) }
                        .buttonStyle(IWCardPressStyle())
                    if entry.id != entries.last?.id { Divider() }
                }
            }
            NavigationLink { FavoritesPage() } label: {
                Label(tr(grouped: "Tous les favoris (\(model.favorites.items.count))"), systemImage: "star")
                    .font(IWTheme.labelMedium()).foregroundStyle(IWTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: IWTheme.touchTarget)
            }
            .accessibilityIdentifier("favorites-all")
        }
    }

    private func recent_row(_ entry: HistoryEntry) -> some View {
        HStack(spacing: IWTheme.cardSpacing) {
            ActivityThumbnail(entry: entry)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(IWTheme.labelMedium())
                    .foregroundStyle(IWTheme.textPrimary)
                    .lineLimit(2)
                Text(Formatters.session_date(entry.startDate))
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if let distance = entry.distanceMeters {
                    Text(distance_label(distance))
                        .font(IWTheme.labelMedium())
                        .foregroundStyle(IWTheme.textPrimary)
                }
                Text(Formatters.duration_string(seconds: entry.activeSeconds))
                    .font(IWTheme.label())
                    .foregroundStyle(IWTheme.textSecondary)
            }
            .monospacedDigit()
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Tous les favoris, triés par date.
struct FavoritesPage: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedList {
            ForEach(model.favorite_entries) { entry in
                NavigationLink { HistoryEntryDetail(entry: entry) } label: {
                    HStack(spacing: 12) {
                        ActivityThumbnail(entry: entry)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).font(.headline)
                            Text(Formatters.session_date(entry.startDate)).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                        }
                        Spacer()
                        if let meters = entry.distanceMeters {
                            Text(Formatters.distance_string(meters: meters, unitSystem: model.settings.unitSystem)).font(.subheadline.monospacedDigit())
                        }
                    }
                }
                .swipeActions {
                    SwipeButton(tr("Retirer"), "star.slash", .favorite) { model.toggle_favorite(entry) }
                }
            }
        }
        .navigationTitle(tr("Favoris"))
        .overlay {
            if model.favorites.items.isEmpty {
                ContentUnavailableView(tr("Aucun favori"), systemImage: "star", description: Text(tr("Touche l’étoile d’une séance pour la retrouver ici.")))
            }
        }
    }
}

/// Séance en cours sur la montre. Vue à part : une mesure reçue toutes les cinq secondes ne redessine que ce bandeau.
private struct LiveBanner: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        if let snapshot = model.liveSnapshot, snapshot.state != "ended" { live_banner(snapshot) }
    }

    private func live_banner(_ snapshot: LiveSessionSnapshot) -> some View {
        let title = banner_title(snapshot)
        let icon = banner_icon(snapshot)
        let tint = banner_tint(snapshot)
        return NavigationLink {
            LiveSessionView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(IWTheme.labelMedium())
                        .foregroundStyle(IWTheme.textPrimary)
                    Text(tr(grouped: "\(Formatters.duration_string(seconds: snapshot.elapsedActiveSeconds)) · \(distance_label(snapshot.distanceMeters)) · suivi depuis l'Apple Watch"))
                        .font(IWTheme.label())
                        .monospacedDigit()
                        .foregroundStyle(IWTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IWTheme.textSecondary)
            }
            .padding(IWTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .iw_card()
        }
        .buttonStyle(IWCardPressStyle())
        // Identifiant sur le lien lui-même : le bouton XCUITest porte alors
        // exactement cet identifiant (les enfants ne le concatènent pas).
        .accessibilityIdentifier("live-banner")
    }

    private func banner_title(_ snapshot: LiveSessionSnapshot) -> String {
        if snapshot.isPaused {
            return tr("Séance en pause")
        }
        return tr("Séance en cours")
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

    private func distance_label(_ meters: Double) -> String {
        Formatters.distance_string(meters: meters, unitSystem: model.settings.unitSystem)
    }
}

/// Avancement de la lecture de l'historique, à part pour la même raison.
private struct PreparationNote: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        if model.digests.isPreparing { IndexingNote(done: model.digests.done, total: model.digests.total) }
    }
}

/// Distance de la semaine, du mois ou de l'année.
private struct ProgressionCard: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var progressionPeriod: ProgressionPeriod = .week

    private enum ProgressionPeriod: String, CaseIterable {
        case week = "Semaine", month = "Mois", year = "Année"

        var summaryTitle: String {
            switch self {
            case .week: return tr("Cette semaine")
            case .month: return tr("Ce mois-ci")
            case .year: return tr("Cette année")
            }
        }
    }

    private var week_start: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
    }

    /// Période civile entière : les jours à venir restent visibles, vides.
    private var progression_bars: (bars: [PeriodBar], runs: [RunningSession]) {
        let calendar = Calendar.current, now = Date()
        let span: DateInterval
        switch progressionPeriod {
        case .week: span = DateInterval(start: week_start, end: calendar.date(byAdding: .day, value: 7, to: week_start) ?? now)
        case .month: span = calendar.dateInterval(of: .month, for: now) ?? DateInterval(start: now, end: now)
        case .year: span = calendar.dateInterval(of: .year, for: now) ?? DateInterval(start: now, end: now)
        }
        let component: Calendar.Component = progressionPeriod == .year ? .month : .day
        let runs = model.statistics_sessions.filter { $0.startDate >= span.start && $0.startDate <= now }
        var meters: [Date: Double] = [:]
        for run in runs { if let date = calendar.dateInterval(of: component, for: run.startDate)?.start { meters[date, default: 0] += run.distanceMeters } }
        var bars: [PeriodBar] = [], date = span.start
        while date < span.end, let next = calendar.date(byAdding: component, value: 1, to: date) {
            bars.append(PeriodBar(date: date, value: model.units.length(meters[date] ?? 0)))
            date = next
        }
        return (bars, runs)
    }

    var body: some View {
        let (bars, runs) = progression_bars
        return VStack(alignment: .leading, spacing: 12) {
            Label(tr("Progression"), systemImage: "chart.line.uptrend.xyaxis").font(IWTheme.sectionTitle()).foregroundStyle(IWTheme.textPrimary)
            // La période d'abord : elle commande les chiffres et le graphique placés dessous.
            if IWTheme.isLiquid {
                LiquidPicker(options: ProgressionPeriod.allCases, selection: $progressionPeriod) { tr(stored: $0.rawValue) }
            } else {
                Picker(tr("Période"), selection: $progressionPeriod) {
                    ForEach(ProgressionPeriod.allCases, id: \.self) { Text(tr(stored: $0.rawValue)).tag($0) }
                }.pickerStyle(.segmented)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(progressionPeriod.summaryTitle).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textSecondary)
                RisingNumber(value: runs.reduce(0) { $0 + $1.distanceMeters }) { distance_label($0) }
                    .font(.system(.title, design: IWTheme.numbers, weight: .semibold)).foregroundStyle(IWTheme.metricDistance).monospacedDigit()
                HStack(spacing: IWTheme.cardSpacing) {
                    MetricCard(title: tr("Courses"), value: "\(runs.count)", systemImage: "figure.run", tint: IWTheme.accent, size: .secondary)
                    MetricCard(title: tr("Temps de course"), value: Formatters.duration_string(seconds: runs.reduce(0) { $0 + $1.activeDuration }), systemImage: "timer", tint: IWTheme.accent, size: .secondary)
                }
            }
            ChartStateView(phase: !model.statistics_catalog_loaded && !model.statistics_catalog_failed && runs.isEmpty ? .loading : .ready,
                           isEmpty: runs.isEmpty, height: 170,
                           emptyMessage: model.statistics_catalog_failed ? tr("Santé est indisponible et aucune course locale n’est enregistrée sur cette période.") : tr("Aucune course \(progressionPeriod.summaryTitle.lowercased())."),
                           systemImage: "figure.run") {
                PeriodBarChart(bars: bars, unit: progressionPeriod == .year ? .month : .day, tint: IWTheme.metricDistance,
                               format: { "\(model.units.number($0, 2)) \(model.units.lengthUnit)" }, height: 145, identifier: "home-progress-chart", showsMean: false)
            }
        }
        .padding(IWTheme.cardPadding)
        .iw_card()
    }

    private func distance_label(_ meters: Double) -> String {
        Formatters.distance_string(meters: meters, unitSystem: model.settings.unitSystem)
    }
}
