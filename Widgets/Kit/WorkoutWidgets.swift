import AppIntents
import SwiftUI
import WidgetKit
#if os(iOS)
import iWorkoutShared
#endif

@main
struct WorkoutWidgets: WidgetBundle {
    init() { WidgetLanguage.refresh() }

    var body: some Widget {
        #if os(watchOS)
        LauncherWidget()
        #endif
        RacePaceWidget()
        #if os(iOS)
        DayWidget()
        WorkoutToolsWidget()
        RunLiveWidget()
        #endif
    }
}

/// Langue des textes : celle de l'app sur l'iPhone, celle de la montre pour ses complications.
enum WidgetLanguage {
    static func refresh() {
        #if os(iOS)
        AppLanguage.apply(DayShareStore.language, persists: false)
        #else
        AppLanguage.apply(nil, persists: false)
        #endif
    }
}

enum RaceLength: String, AppEnum, Sendable {
    case five, ten, fifteen, half, full
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Distance" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.five: "5 km", .ten: "10 km", .fifteen: "15 km", .half: "Semi-marathon", .full: "Marathon"]
    }
    var kilometers: Double {
        switch self {
        case .five: 5
        case .ten: 10
        case .fifteen: 15
        case .half: 21.0975
        case .full: 42.195
        }
    }
    var name: String {
        switch self {
        case .five: "5 km"
        case .ten: "10 km"
        case .fifteen: "15 km"
        case .half: tr("Semi")
        case .full: tr("Marathon")
        }
    }
}

struct RacePaceConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Objectif d’allure" }
    @Parameter(title: "Distance", default: .ten) var distance: RaceLength
    @Parameter(title: "Chrono en minutes", default: 50, inclusiveRange: (5, 1440)) var minutes: Int
    @Parameter(title: "Secondes supplémentaires", default: 0, inclusiveRange: (0, 59)) var seconds: Int
}

private struct PaceEntry: TimelineEntry {
    let date: Date
    let kilometerPace: String
    let distance: String
    let total: String
    let half: String

    init(_ configuration: RacePaceConfiguration) {
        WidgetLanguage.refresh()
        date = Date()
        let duration = min(max(configuration.minutes, 5), 1440) * 60 + min(max(configuration.seconds, 0), 59)
        let pace = Int((Double(duration) / configuration.distance.kilometers).rounded())
        kilometerPace = String(format: "%d:%02d", pace / 60, pace % 60)
        distance = configuration.distance.name
        func time(_ seconds: Int) -> String {
            if seconds < 3600 { return String(format: "%d:%02d", seconds / 60, seconds % 60) }
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        total = time(duration)
        half = time((duration + 1) / 2)
    }
}

private struct PaceProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PaceEntry { PaceEntry(RacePaceConfiguration()) }
    func snapshot(for configuration: RacePaceConfiguration, in context: Context) async -> PaceEntry {
        PaceEntry(configuration)
    }
    func timeline(for configuration: RacePaceConfiguration, in context: Context) async -> Timeline<PaceEntry> {
        Timeline(entries: [PaceEntry(configuration)], policy: .never)
    }
    func recommendations() -> [AppIntentRecommendation<RacePaceConfiguration>] {
        [AppIntentRecommendation(intent: RacePaceConfiguration(), description: tr("10 km en 50 min"))]
    }
}

private struct PaceCard: View {
    let entry: PaceEntry
    @Environment(\.widgetFamily) private var family

    @ViewBuilder var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(entry.distance) · \(entry.kilometerPace) /km")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "target").widgetAccentable()
                Text(entry.kilometerPace).font(.headline).minimumScaleFactor(0.55)
                Text("/km").font(.caption2)
            }.monospacedDigit()
        #if os(watchOS)
        case .accessoryCorner:
            Image(systemName: "figure.run").widgetAccentable()
                .widgetLabel { Text("\(entry.kilometerPace) /km") }
        #endif
        default:
            VStack(alignment: .leading, spacing: 3) {
                Label(tr(grouped: "Objectif · \(entry.distance)"), systemImage: "target")
                    .widgetAccentable().font(.caption.bold())
                Text("\(entry.kilometerPace) /km").font(.title2.bold().monospacedDigit())
                Text(tr(grouped: "Arrivée · \(entry.total)")).font(.caption.monospacedDigit())
                #if os(iOS)
                if family == .systemSmall {
                    Divider()
                    Text(tr(grouped: "Mi-course · \(entry.half)")).font(.caption2.monospacedDigit())
                }
                #endif
            }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct RacePaceWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "iWorkoutRacePace", intent: RacePaceConfiguration.self, provider: PaceProvider()) { entry in
            PaceCard(entry: entry)
                .containerBackground(.background, for: .widget)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tr(grouped: "Objectif \(entry.distance) en \(entry.total), allure de \(entry.kilometerPace) par kilomètre"))
                #if os(iOS)
                .widgetURL(URL(string: "iworkout-action://routes"))
                #endif
        }
        .configurationDisplayName(tr("Allure cible"))
        .description(tr("Choisis une distance et ton chrono pour afficher l’allure moyenne à tenir."))
        #if os(iOS)
        .supportedFamilies([.systemSmall, .accessoryInline, .accessoryCircular, .accessoryRectangular])
        #else
        .supportedFamilies([.accessoryCorner, .accessoryInline, .accessoryCircular, .accessoryRectangular])
        #endif
    }
}

#if os(iOS)
import ActivityKit

private struct ToolsProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date = Date()
        init() { WidgetLanguage.refresh() }
    }
    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry()], policy: .never))
    }
}

private struct WorkoutToolsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "iWorkoutLaunch", provider: ToolsProvider()) { _ in
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    action(tr("Entraînements"), icon: "calendar", target: "training")
                    action(tr("Parcours"), icon: "map", target: "routes")
                }
                GridRow {
                    action(tr("Journal"), icon: "book.closed", target: "journal")
                    action(tr("Suivi live"), icon: "figure.run", target: "live")
                }
            }
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName(tr("Mes outils"))
        .description(tr("Accès direct au calendrier, aux parcours, au journal et au suivi."))
        .supportedFamilies([.systemMedium])
    }

    private func action(_ label: String, icon: String, target: String) -> some View {
        Link(destination: URL(string: "iworkout-action://\(target)")!) {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(.blue).widgetAccentable()
                Text(label).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.68)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .background(.blue.opacity(0.09), in: .rect(cornerRadius: 12))
        }
    }
}

private struct RunLiveWidget: Widget {
    private func icon(_ context: ActivityViewContext<RunLiveAttributes>) -> String {
        context.isStale ? "antenna.radiowaves.left.and.right.slash" : context.state.paused ? "pause.fill" : "figure.run"
    }
    private func title(_ context: ActivityViewContext<RunLiveAttributes>) -> String {
        context.isStale ? tr("Signal en attente") : context.state.paused ? tr("En pause") : tr("Course")
    }
    private func values(_ context: ActivityViewContext<RunLiveAttributes>) -> some View {
        HStack {
            Text(context.state.elapsed)
            Spacer()
            Text(context.state.distance)
            if let pace = context.state.pace, !context.state.paused {
                Spacer()
                Text(pace)
            }
        }
        .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
        .privacySensitive()
    }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunLiveAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(title(context), systemImage: icon(context)).font(.subheadline.bold())
                    Spacer()
                    Text(context.state.sampleDate, style: .time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                values(context)
            }.padding()
            .widgetURL(URL(string: "iworkout-action://live"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(title(context), systemImage: icon(context)).lineLimit(1).minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.sampleDate, style: .time).font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) { values(context).padding(.horizontal) }
            } compactLeading: {
                Image(systemName: icon(context)).foregroundStyle(.cyan)
            } compactTrailing: {
                Text(context.isStale ? "…" : context.state.distance).font(.caption.monospacedDigit()).privacySensitive()
            } minimal: {
                Image(systemName: icon(context)).foregroundStyle(.cyan)
            }.widgetURL(URL(string: "iworkout-action://live"))
        }
    }
}
#endif
