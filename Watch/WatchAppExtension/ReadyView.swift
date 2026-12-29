import SwiftUI
import iWorkoutShared

/// Avant le départ : signal GPS et fréquence cardiaque en direct, réglages dans les coins.
struct ReadyView: View {
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.scenePhase) private var phase
    let sport: WorkoutSport
    let detail: String
    let close: () -> Void
    let start: () -> Void
    @State private var sheet: WorkoutOptionsSheet?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(sport.title).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(WatchTheme.lime)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            Spacer(minLength: 0)
            // Relu chaque seconde : un signal perdu ne produit aucune mise à jour.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 8) {
                    if sport.isOutdoor {
                        // À l'arrêt, le système espace ses relevés sans que le signal soit perdu.
                        let signal = WorkoutBadge.signal(engine.readyPosition, now: context.date, paused: false, maxAge: 60)
                        row(signal.color == nil ? "location.slash.fill" : "location.fill", signal.color ?? .gray, signal.label,
                            level: signal.color == .green ? 3 : signal.color == .orange ? 2 : signal.color == nil ? 0 : 1)
                    }
                    heart(now: context.date)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Image(systemName: "chevron.left") }.accessibilityLabel("Retour")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .screens } label: { Image(systemName: "rectangle.stack") }
                    .accessibilityLabel("Écrans").accessibilityIdentifier("ready-screens")
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { sheet = .alerts } label: { Image(systemName: "bell.fill") }
                    .accessibilityLabel("Vibrations et alertes").accessibilityIdentifier("ready-alerts")
                Button(action: start) { Image(systemName: "play.fill").foregroundStyle(.black) }
                    .controlSize(.large).buttonStyle(.borderedProminent).buttonBorderShape(.circle).tint(WatchTheme.lime)
                    .accessibilityLabel("Démarrer").accessibilityIdentifier("ready-start")
                if sport.isRun {
                    Button { sheet = .programs } label: { Image(systemName: "list.bullet") }
                        .accessibilityLabel("Séances guidées").accessibilityIdentifier("ready-programs")
                } else { Color.clear.frame(width: 36, height: 36).accessibilityHidden(true) }
            }
        }
        .sheet(item: $sheet) { WorkoutOptionsView(sheet: $0, sport: sport) }
        .task(id: phase == .background) {
            guard phase != .background else { return engine.cool_down() }
            await engine.warm_up(sport)
            // Écran oublié : les capteurs s'éteignent pour épargner la batterie.
            do { try await Task.sleep(for: .seconds(300)) } catch { return }
            sheet = nil
            close()
        }
    }

    private func heart(now: Date) -> some View {
        let fresh = engine.readyHeartRate.flatMap { now.timeIntervalSince($0.timestamp) <= 30 ? $0.value : nil }
        return HStack(spacing: 8) {
            Image(systemName: "heart.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(fresh == nil ? .gray : WatchTheme.heart).frame(width: 26)
            if let fresh {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(WatchTheme.number(fresh)).font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                    Text("BPM").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                }
            } else { Text("Recherche du cœur").font(.system(size: 17, weight: .medium, design: .rounded)) }
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .ignore).accessibilityLabel(fresh.map { "Fréquence cardiaque \(Int($0.rounded()))" } ?? "Recherche de la fréquence cardiaque")
    }

    private func row(_ symbol: String, _ color: Color, _ text: String, level: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(color).frame(width: 26)
            Text(text).font(.system(size: 17, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            SignalBars(level: level, color: color)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityIdentifier("ready-gps")
    }
}

enum WorkoutOptionsSheet: String, Identifiable { case alerts, screens, programs; var id: String { rawValue } }

/// Réglages ouverts depuis un coin, avant le départ comme pendant la séance.
struct WorkoutOptionsView: View {
    let sheet: WorkoutOptionsSheet
    let sport: WorkoutSport

    var body: some View {
        NavigationStack {
            switch sheet {
            case .alerts: AlertOptions()
            case .screens: ScreenOptions(sport: sport)
            case .programs: ProgramListView()
            }
        }
        .presentationBackground(.black)
    }
}

private struct AlertToggle: View {
    let alert: SessionAlert
    @AppStorage private var isOn: Bool

    init(_ alert: SessionAlert) {
        self.alert = alert
        _isOn = AppStorage(wrappedValue: alert.isOnByDefault, alert.key)
    }

    var body: some View { Toggle(alert.title, isOn: $isOn).tint(WatchTheme.lime).accessibilityIdentifier(alert.key) }
}

private struct AlertOptions: View {
    var body: some View {
        List {
            Section {
                ForEach(SessionAlert.vibrations) { AlertToggle($0) }
            } header: { Text("Vibrations") } footer: { Text("Les segments sont les étapes d’une séance guidée. Une zone est signalée après 10 secondes.") }
            Section { AlertToggle(.banner) } header: { Text("À l’écran") } footer: { Text("Temps du kilomètre ou nouvelle zone, pendant quelques secondes.") }
        }
        .navigationTitle("Alertes")
    }
}

private struct ScreenOptions: View {
    @Environment(WorkoutEngine.self) private var engine
    let sport: WorkoutSport

    var body: some View {
        let shown = engine.screens(for: sport)
        List {
            Section {
                ForEach(engine.phone_screens(for: sport)) { screen in
                    let isOn = shown.contains { $0.id == screen.id }
                    Toggle(isOn: Binding(get: { isOn }, set: { engine.show_screen(screen.id, $0, for: sport) })) {
                        Label { Text(screen.title) } icon: { Image(systemName: screen.kind.symbol).foregroundStyle(WatchTheme.lime) }
                    }
                    // Le dernier écran affiché reste.
                    .tint(WatchTheme.lime).disabled(isOn && shown.count == 1)
                }
            } header: { Text("Écrans affichés") } footer: { Text("L’ordre et les mesures se choisissent sur l’iPhone.") }
            Section { AlertToggle(.largeDimmed) } header: { Text("Poignet baissé") } footer: {
                Text("Garde seulement le temps, la distance, l’allure et le cœur, en grand.")
            }
            Section {
                Text("La durée d’éclairage appartient à la montre. Pour l’allonger : Réglages, Luminosité et affichage, puis Durée d’éveil : 70 secondes. Active aussi Toujours activé.")
                    .font(.footnote)
            } header: { Text("Écran qui s’éteint") }
        }
        .navigationTitle("Écrans")
    }
}

/// Mesures principales en grand, quand l'écran est atténué.
struct DimmedMetrics: View {
    @Environment(WorkoutEngine.self) private var engine

    var body: some View {
        let live = engine.liveMetrics
        VStack(alignment: .leading, spacing: 0) {
            WorkoutClock(size: 44)
            if engine.sport.hasDistance {
                MetricLine(value: WatchTheme.number(live.distanceMeters / 1000, decimals: 2), unit: "KM", size: 44)
                MetricLine(value: WatchTheme.pace(live.currentPaceSecPerKm), unit: "/KM", size: 44)
            }
            MetricLine(value: WatchTheme.number(live.heartRateBpm), unit: "BPM", size: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.horizontal, 8).background(.black)
    }
}

/// Kilomètre franchi ou nouvelle zone.
struct NoticeBanner: View {
    let notice: WorkoutNotice

    var body: some View {
        let color = notice.zone.map { WatchTheme.zone($0) } ?? WatchTheme.lime
        VStack(spacing: 0) {
            Text(notice.title).font(.system(size: 18, weight: .semibold, design: .rounded))
            Text(notice.value).font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity)
        .background(color, in: RoundedRectangle(cornerRadius: 24)).padding(.horizontal, 6)
        .accessibilityElement(children: .combine).accessibilityIdentifier("workout-notice")
    }
}
