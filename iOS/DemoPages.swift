#if DEBUG
import SwiftUI
import iWorkoutShared

/// Attend que la fiche soit lue, puis crée son image.
private struct DemoPicture: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var detail: SessionDetailModel
    init(session: RunningSession) { _detail = State(initialValue: SessionDetailModel(session: session)) }
    var body: some View {
        Group { if detail.phase(.context) == .ready, detail.phase(.air) == .ready { SessionPictureView(detail: detail) } else { ProgressView() } }
            .onAppear { detail.start(model) }
    }
}

/// Ouvre directement une page pour les vérifications (`--demo-page load`), avec les données simulées.
struct DemoPages: View {
    @Environment(PhoneAppModel.self) private var model
    let name: String
    @State private var complete: RunningSession?

    var body: some View {
        NavigationStack { page }.tint(IWTheme.accent)
            .task {
                await model.refresh_statistics_catalog()
                await model.refresh_wellness()
            }
    }

    private var session: RunningSession? {
        let runs = model.statistics_sessions
        return runs.indices.contains(rank) ? runs[rank] : runs.first
    }

    /// Première séance dont le tracé est complet.
    private func findTrack(_ accepts: (RunningSession) -> Bool = { _ in true }) async {
        for item in model.sessions where complete == nil {
            if let full = await model.full_session(item), full.gpsPoints.count > 1, accepts(full) { complete = full }
        }
    }

    private var strengthSession: RunningSession? {
        let all = model.strength.sessions
        return all.indices.contains(rank) ? all[rank] : all.first
    }

    private var rank: Int { LaunchArguments.value("--demo-index").flatMap(Int.init) ?? 0 }

    @ViewBuilder private var page: some View {
        switch name {
        case "look": AppearanceSettings()
        case "readiness": ReadinessView()
        case "observations": ObservationsView()
        case "observation": first(model.digests.athlete?.observations.first) { ObservationDetail(item: $0) }
        case "level": LevelPage()
        case "load": LoadPage()
        case "efficiency": EfficiencyPage()
        case "technique": TechniquePage()
        case "terrain": TerrainPage()
        case "routes": UsualRoutesPage()
        case "route": first(model.digests.athlete?.routes.first) { UsualRoutePage(route: $0) }
        case "heatmap": HeatmapPage()
        case "guide": GuideView(guide: .effectiveVO2)
        case "icons": AppIconPicker()
        case "widget": DayWidgetPreview()
        case "live": LiveSessionView()
        case "guides": GuideLibrary()
        case "comparison": SessionComparisonView()
        case "projection": first(model.digests.athlete?.projections.first { $0.target == 21_097.5 }) { RaceProjectionView(projection: $0) }
        case "composer": TrainingProgramEditor(program: TrainingProgram.templates[rank % TrainingProgram.templates.count]) { _ in true }
        case "strength-composer": StrengthProgramEditor(program: TrainingProgram.strengthTemplates[rank % TrainingProgram.strengthTemplates.count]) { _ in true }
        case "planner": TrainingPlannerView()
        case "goals": TrainingGoalsView()
        case "strength": StrengthPage()
        case "strength-session": first(strengthSession) { SessionDetailIOSView(session: $0) }
        case "strength-editor": first(strengthSession) { StrengthEditor(session: $0) }
        case "journal": JournalView()
        case "gear": GearListView()
        case "watch": WatchSettingsView()
        case "library": EditedSessionsLibrary()
        case "workshop": RouteWorkshop(session: nil)
        case "tools": WorkoutTools(session: nil)
        case "session": first(session) { SessionDetailIOSView(session: $0) }
        case "editor": first(complete) { SessionEditorView(session: $0) }.task(id: model.sessions.count) { await findTrack() }
        case "session-course": first(complete) { RouteWorkshop(session: $0) }.task(id: model.sessions.count) { await findTrack() }
        case "session-planner": first(session) { TrainingPlannerView(session: $0) }
        case "session-comparison": first(session) { SessionComparisonView(initial: [$0.id]) }
        case "stats": StatsDashboardView()
        case "picture": first(complete) { DemoPicture(session: $0) }.task(id: model.sessions.count) { await findTrack() }
        case "session-journal": first(session) { JournalView(session: $0) }
        case "sleep": SleepView()
        case "night": ScrollView { VStack(spacing: 14) {
            OverviewPanel { NightSummary(detail: Self.night) }
            SleepNightCard(title: "Nuit précédente", systemImage: "bed.double", detail: Self.night, isWindowClosed: true, noEpisodeMessage: "") {}
        }.padding() }.screen_background()
        case "story": first(session) { InstagramStoryExportView(session: $0, place: "La Rochelle") }
        case "activities": ActivitiesView()
        case "home": HomeView(selectedTab: .constant(0))
        case "trends": StatsDashboardView(theme: .form)
        case "volumes": SportVolumeView()
        case "media": MediaPacePage()
        case "session-media": first(complete) { SessionDetailIOSView(session: $0) }.task(id: model.sessions.count) { await findTrack { !$0.mediaEvents.isEmpty } }
        case "video": first(complete) { SessionVideoView(session: $0, place: "Bois de Vincennes") }.task(id: model.sessions.count) { await findTrack() }
        case "merge": first(model.sessions.count > 1 ? model.sessions : nil) { MergeActivitiesView(entries: $0.prefix(2).map { .session($0) }) {} }
        case "strava": first(complete) { StravaExportSheet(session: $0) }.task(id: model.sessions.count) { await findTrack() }
        case "favorites": FavoritesPage()
        case "conditions": LocalConditionsPage().task { await model.refresh_local() }
        case "home-layout": HomeLayoutEditor(layout: .constant(HomeLayout()))
        default: ContentUnavailableView("Page inconnue : \(name)", systemImage: "questionmark")
        }
    }

    /// Nuit simulée : cinq cycles, réveils brefs. Uniquement pour les captures.
    private static let night: NightDetail = {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-46 * 60)
        let plan: [(String, Double)] = [("éveillé", 6), ("essentiel", 18), ("profond", 38), ("essentiel", 22), ("paradoxal", 11), ("éveillé", 2),
            ("essentiel", 26), ("profond", 27), ("essentiel", 24), ("paradoxal", 19), ("essentiel", 34), ("profond", 12), ("essentiel", 21), ("éveillé", 4),
            ("paradoxal", 27), ("essentiel", 41), ("paradoxal", 32), ("éveillé", 1), ("essentiel", 29), ("paradoxal", 24), ("essentiel", 13), ("éveillé", 3)]
        var date = start
        let segments = plan.map { stage, minutes in
            defer { date += minutes * 60 }
            return SleepRecoveryMath.SleepSegment(start: date, end: date + minutes * 60, stageName: stage, sourceName: "Apple Watch simulée")
        }
        let episode = SleepRecoveryMath.episodes_from_segments(segments).first!
        let heart = (0..<90).map { MetricSample(timestamp: start + Double($0) * 300, value: 52 + 6 * cos(Double($0) / 9)) }
        func series(_ mean: Double, _ swing: Double) -> [MetricSample] {
            (0..<16).map { MetricSample(timestamp: start + Double($0) * 1_700, value: mean + swing * sin(Double($0))) }
        }
        let hrv = series(64, 12), breath = series(14.2, 1), oxygen = series(96, 1)
        return NightDetail(report: SleepRecoveryMath.night_report(episode: episode, heartRateSamples: heart, hrvSdnnSamples: hrv, respiratoryRateSamples: breath, spo2Samples: oxygen),
                           segments: segments, wakeCount: 5, wakeTotalSeconds: 960, heartRateSamples: heart, hrvSdnnSamples: hrv,
                           respiratoryRateSamples: breath, spo2Samples: oxygen, wristTemperatureCelsiusSamples: series(35.6, 0.2))
    }()

    static let recovery = RecoveryReport(night: night.report, otherNights: [], baselineHR7DaysBpm: 54, baselineHR28DaysBpm: 55, hrDeviation7DaysPercent: -2,
                                         hrDeviation28DaysPercent: -4, baselineHRV7DaysMs: 60, hrvDeviation7DaysPercent: 6, computedAt: Date(),
                                         nightDetail: night, previousNightDetail: night)

    @ViewBuilder private func first<Item, Page: View>(_ item: Item?, @ViewBuilder _ page: (Item) -> Page) -> some View {
        if let item { page(item) } else { ProgressView("Préparation…") }
    }
}
#endif
