import SwiftUI
import UserNotifications
import iWorkoutShared

struct TrainingSessionPicker: View {
    let event: TrainingEvent
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedList {
            if model.sessions.isEmpty {
                ContentUnavailableView("Aucune activité locale", systemImage: "figure.run",
                                       description: Text("Tu peux aussi ouvrir ce comparateur depuis une activité importée."))
            }
            ForEach(model.sessions.sorted { abs($0.startDate.timeIntervalSince(event.date)) < abs($1.startDate.timeIntervalSince(event.date)) }) { session in
                NavigationLink {
                    TrainingReviewView(event: event, session: session)
                } label: {
                    VStack(alignment: .leading) {
                        Text(session.startDate.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                        Text("\(session.activityTypeName) · \(Formatters.distance_string(meters: session.distanceMeters))")
                    }
                }
            }
        }.navigationTitle("Activité réalisée")
    }
}

struct TrainingReviewView: View {
    let event: TrainingEvent
    let session: RunningSession
    @Environment(PhoneAppModel.self) private var model
    @State private var library = TrainingLibrary.shared
    @State private var review: TrainingReview?
    @State private var previous: TrainingReview?
    @State private var error: String?
    @State private var manual: [Int: Double] = [:]
    @State private var seconds = 60.0
    @State private var confirming = false
    @State private var linked = false

    private var associated: Bool {
        linked || library.events.contains { $0.id == event.id && $0.sessionID == session.id }
    }

    var body: some View {
        ThemedList {
            Section {
                Text(event.program.name).font(.headline)
                Text(session.startDate.formatted(date: .complete, time: .shortened))
                if associated {
                    Label("Sortie associée", systemImage: "checkmark.circle.fill").foregroundStyle(IWTheme.metricElevation)
                } else {
                    Button("Associer dans l’historique", systemImage: "link") { confirming = true }
                }
            } footer: {
                Text("Estimation depuis le départ, hors pauses. Les limites des étapes sont reconstruites à partir du programme. Une moyenne dans la cible ne garantit pas que toute l’étape est dans la zone.")
            }
            if let review {
                summary(review)
                Section("Par étape") {
                    ForEach(review.rows) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(row.id + 1). \(row.block.title) · \(row.block.goalText)").font(.headline)
                            if row.block.target != .none {
                                Text("Cible · \(row.block.targetText)").font(.subheadline)
                                if let value = row.targetMean, let ok = row.inRange {
                                    Label(row.block.target.formatted(value), systemImage: ok ? "checkmark.circle.fill" : "arrow.up.arrow.down.circle")
                                        .foregroundStyle(ok ? IWTheme.metricElevation : IWTheme.metricPace)
                                        .accessibilityLabel("\(row.block.target.formatted(value)), \(ok ? "dans la cible" : "hors cible")")
                                } else { Text("Mesures insuffisantes pour cette cible").font(.caption) }
                            }
                            if let share = row.targetShare {
                                Text("Dans la cible \(share.formatted(.percent.precision(.fractionLength(0)))) du temps").font(.caption)
                            }
                            if row.isCut { Text("Étape écourtée").font(.caption) }
                            let duration = Formatters.duration_string(seconds: row.seconds)
                            let distance = row.meters.map { " · \(Formatters.distance_string(meters: $0))" } ?? ""
                            let pace = row.pace.map { " · \(Formatters.pace_string(sec_per_km: $0))" } ?? ""
                            Text(duration + distance + pace).font(.caption.monospacedDigit()).foregroundStyle(IWTheme.textSecondary)
                            if let change = row.heartChange {
                                Text("Variation de FC en récupération · \(change.formatted(.number.sign(strategy: .always()).precision(.fractionLength(0)))) bpm")
                                    .font(.footnote)
                            }
                            if manual[row.id] != nil { Text("Durée indiquée manuellement").font(.caption) }
                        }.padding(.vertical, 4)
                    }
                }
                if let issue = review.interruptedReason {
                    Section("Étape \(review.rows.count + 1)") {
                        Text(issue)
                        if session.guided == nil {
                        TimeControl(label: "Durée active", value: $seconds)
                        TextField("Durée en secondes", value: $seconds, format: .number.grouping(.never)).keyboardType(.numberPad)
                        Button("Utiliser cette durée") { manual[review.rows.count] = seconds }
                            .disabled(!(1...86400).contains(seconds))
                        }
                    }
                }
                if !manual.isEmpty {
                    Button("Réinitialiser les durées manuelles") { manual = [:] }
                    Text("Ces durées servent uniquement à cette comparaison.").font(.footnote)
                }
            } else if let error {
                Text(error)
            } else { ProgressView("Calcul des étapes") }
        }
        .navigationTitle("Prévu et réalisé").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Associer cette sortie au programme ? Le lien précédent sera remplacé, les mesures seront conservées.",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Associer") {
                linked = library.update { archive in
                    if let i = archive.events.firstIndex(where: { $0.id == event.id }) {
                        archive.events[i].sessionID = session.id
                    } else {
                        archive.events.append(.init(date: session.startDate, program: event.program, zones: event.zones, sessionID: session.id))
                    }
                }
            }
        }
        .task(id: manual) {
            review = nil
            error = nil
            let previousID = library.events.filter {
                $0.date < session.startDate && $0.program.blocks == event.program.blocks &&
                $0.sessionID != nil && $0.sessionID != session.id
            }.max { $0.date < $1.date }?.sessionID
            let summary = model.sessions.first { $0.id == previousID }
            let older = if let summary { await model.full_session(summary) } else { RunningSession?.none }
            guard let session = await model.full_session(session) else {
                error = "Les mesures de cette séance ne sont plus lisibles."
                return
            }
            let work = Task.detached(priority: .userInitiated) { [manual] in
                let result = try TrainingReview.compute(event.program, session: session, zones: event.zones, manualDurations: manual)
                let last = older.flatMap { try? TrainingReview.compute(event.program, session: $0, zones: event.zones) }
                return (result, last)
            }
            do {
                let value = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                try Task.checkCancellation()
                (review, previous) = value
            } catch where !Task.isCancelled { self.error = error.localizedDescription }
            catch {}
        }
    }

    private func summary(_ result: TrainingReview) -> some View {
        Section {
            let percent = Double(result.rows.count) / Double(result.plannedCount)
            LabeledContent("Étapes couvertes", value: "\(result.rows.count)/\(result.plannedCount) · \(percent.formatted(.percent.precision(.fractionLength(0))))")
            ProgressView(value: percent)
            if result.targetCount > 0 {
                LabeledContent("Moyennes dans la cible", value: "\(result.matched)/\(result.targetCount)")
            }
            if let drift = result.drift { LabeledContent("Dérive cardiaque globale", value: "\(Formatters.number_string(drift)) %") }
            if let stats = result.repetitions {
                LabeledContent("Allure · \(stats.count) efforts", value: Formatters.pace_string(sec_per_km: stats.mean))
                LabeledContent("Variabilité de l’allure", value: "\(Formatters.number_string(stats.variation)) %")
                LabeledContent("Dernier − premier", value: "\(Formatters.number_string(stats.finalDelta)) s/km")
                if let old = previous?.repetitions, old.count == stats.count {
                    LabeledContent("Écart avec la dernière série comparable", value: "\(Formatters.number_string(stats.mean - old.mean)) s/km")
                }
                if stats.finalDelta > 0 {
                    Text("La dernière répétition était plus lente. Compare les récupérations et le terrain avant d’ajuster ton départ.")
                }
            }
            if result.targetCount > result.matched {
                Text("Avant de répéter ce programme, vérifie les cibles des étapes signalées en orange.")
            }
        } header: {
            Text("Bilan estimé")
        } footer: {
            Text("La variabilité compare l’écart-type à l’allure moyenne des efforts identiques. La récupération compare les 10 premières et les 10 dernières secondes. Une moyenne cardio, cadence ou puissance exige 80 % de couverture.")
        }
    }
}

/// Guide au premier plan. La progression automatique est pilotée par les
/// instantanés iWorkout de la montre. Un silence radio ne déclenche rien.
struct TrainingGuide: View {
    let steps: [TrainingBlock]
    let zones: HeartRateZones
    @Environment(PhoneAppModel.self) private var model
    @State private var index = 0
    @State private var anchor: LiveSessionSnapshot?
    @State private var lastAlert: Date?
    @AppStorage("programHaptics") private var haptics = true
    @AppStorage("programVoiceOver") private var voice = true
    @AppStorage("programRange") private var alerts = true
    @AppStorage("programNativeSound") private var nativeSound = false
    @Environment(\.scenePhase) private var phase
    @State private var soundIssue: String?
    @State private var usingTimer = false
    @State private var startedAt: ContinuousClock.Instant?
    @State private var baseSeconds = 0.0
    @State private var currentSeconds = 0.0
    @State private var outside = false
    @State private var progress = 0.0

    var body: some View {
        ThemedList {
            if index < steps.count {
                let step = steps[index]
                Section {
                    Text("Étape \(index + 1) sur \(steps.count)").foregroundStyle(IWTheme.textSecondary)
                    Text(step.title).font(.title.bold())
                    Text(step.goalText).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(step.tint)
                    Text(step.targetText).font(.headline)
                    if anchor != nil && (step.goal == .time || step.goal == .meters) { ProgressView(value: progress) }
                    if anchor == nil { timerControls(step) }
                    if outside { Label("Hors cible", systemImage: "exclamationmark.circle").foregroundStyle(IWTheme.metricPace) }
                    if !usingTimer, let snapshot = model.liveSnapshot, snapshot.state == "running", !snapshot.isPaused, snapshot.sessionID != anchor?.sessionID {
                        Button("Suivre cette séance iWorkout") { anchor = snapshot }
                    }
                    if let anchor {
                        Text("Début du suivi · \(anchor.timestamp.formatted(date: .omitted, time: .standard))")
                        if let last = model.liveSnapshot {
                            Text("Dernier signal · \(last.timestamp.formatted(date: .omitted, time: .standard))")
                        }
                    }
                    Button(index == steps.count - 1 ? "Terminer le guide" : "Étape suivante", systemImage: "forward.end.fill") {
                        advance(model.liveSnapshot)
                    }.iw_prominent().controlSize(.large)
                } footer: {
                    Text("Le guide n’enregistre aucune donnée. Le chronomètre iPhone avance après chaque durée et se met en pause en quittant la page. Pour suivre aussi les distances, lance iWorkout sur la montre. Les autres étapes se valident manuellement. Garde cette page affichée.")
                }
                if index + 1 < steps.count {
                    Section("Ensuite") { TrainingBlockRow(block: steps[index + 1]) }
                }
                Section("Alertes sur cet iPhone") {
                    Toggle("Vibrations", isOn: $haptics)
                    Toggle("Son de notification", isOn: $nativeSound)
                        .onChange(of: nativeSound) { _, enabled in
                            if enabled { Task { await authorizeNativeSound() } }
                        }
                    if let soundIssue { Text(soundIssue).font(.footnote).foregroundStyle(IWTheme.textSecondary) }
                    Toggle("Annonces vocales", isOn: $voice)
                    Toggle("Sortie de cible", isOn: $alerts)
                }
            } else {
                Label("Guide terminé", systemImage: "checkmark.circle.fill")
            }
        }.navigationTitle("Guide de séance")
        .task(id: startedAt) {
            guard let start = startedAt else { return }
            while !Task.isCancelled, index < steps.count, startedAt == start {
                let elapsed = start.duration(to: .now).components
                currentSeconds = baseSeconds + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                if steps[index].goal == .time && currentSeconds >= steps[index].value {
                    advance(nil)
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onChange(of: phase) { _, state in if state != .active { pauseTimer() } }
        .onDisappear { pauseTimer() }
        .onChange(of: model.liveSnapshot) { _, snapshot in
            guard index < steps.count, let anchor, let snapshot, snapshot.sessionID == anchor.sessionID,
                  snapshot.state == "running", !snapshot.isPaused, snapshot.timestamp >= anchor.timestamp else { return }
            let step = steps[index]
            if step.goal == .time { progress = max(0, min(1, (snapshot.elapsedActiveSeconds - anchor.elapsedActiveSeconds) / step.value)) }
            if step.goal == .meters { progress = max(0, min(1, (snapshot.distanceMeters - anchor.distanceMeters) / step.value)) }
            if progress >= 1 { advance(snapshot); return }
            guard alerts, let range = step.range(zones, at: progress) else { outside = false; return }
            let value: Double?
            switch step.target {
            case .none: value = nil
            case .heart, .heartZone: value = snapshot.heartRateBpm
            case .pace: value = snapshot.currentPaceSecPerKm
            case .speed: value = snapshot.currentPaceSecPerKm.flatMap { $0 > 0 ? 3600 / $0 : nil }
            case .cadence: value = snapshot.cadenceSpm
            case .watts, .powerZone: value = snapshot.powerWatts
            }
            outside = value.map { !range.contains($0) } ?? false
            if outside, snapshot.timestamp.timeIntervalSince(lastAlert ?? .distantPast) >= 30 {
                lastAlert = snapshot.timestamp
                if let value {
                    let faster = step.target == .pace ? value < range.lowerBound : value > range.upperBound
                    notify(GuidedWords.advice(faster ? .over : .under, step.target), warning: true)
                }
            }
        }
    }
    @ViewBuilder private func timerControls(_ step: TrainingBlock) -> some View {
        if usingTimer {
            let time = step.goal == .time ? max(0, step.value - currentSeconds) : currentSeconds
            LabeledContent(step.goal == .time ? "Temps restant" : "Temps écoulé", value: Formatters.duration_string(seconds: time))
                .font(.title3.monospacedDigit())
            if step.goal == .time { ProgressView(value: min(currentSeconds / step.value, 1)) }
            if startedAt != nil {
                Button("Pause", systemImage: "pause.circle") { pauseTimer() }.buttonStyle(.borderless)
            } else {
                Button("Reprendre", systemImage: "play.circle") { startedAt = .now }.buttonStyle(.borderless)
            }
        } else {
            Button("Démarrer le chronomètre iPhone", systemImage: "timer") {
                usingTimer = true
                startedAt = .now
                notify(announcement(step), warning: false)
            }.buttonStyle(.borderless)
        }
    }

    private func pauseTimer() {
        guard startedAt != nil else { return }
        baseSeconds = currentSeconds
        startedAt = nil
    }

    private func authorizeNativeSound() async {
        let center = UNUserNotificationCenter.current()
        do {
            let authorized = try await center.requestAuthorization(options: [.sound])
            let settings = await center.notificationSettings()
            guard authorized, settings.soundSetting == .enabled else {
                nativeSound = false
                soundIssue = "Autorise les sons de notification dans les réglages de l’iPhone."
                return
            }
            soundIssue = nil
        } catch {
            nativeSound = false
            soundIssue = error.localizedDescription
        }
    }

    private func advance(_ snapshot: LiveSessionSnapshot?) {
        if anchor != nil { anchor = snapshot }
        index += 1
        if usingTimer {
            currentSeconds = 0
            baseSeconds = 0
            if startedAt != nil { startedAt = index < steps.count ? .now : nil }
        }
        outside = false
        lastAlert = nil
        progress = 0
        notify(index < steps.count ? announcement(steps[index]) : "Séance terminée. Bravo.", warning: false)
    }

    private func announcement(_ step: TrainingBlock) -> String {
        [step.title, GuidedWords.goal(step), GuidedWords.target(step, zones: zones)].compactMap { $0 }.joined(separator: ", ") + "."
    }

    private func notify(_ message: String, warning: Bool) {
        if haptics { UINotificationFeedbackGenerator().notificationOccurred(warning ? .warning : .success) }
        if nativeSound {
            let content = UNMutableNotificationContent()
            content.title = warning ? "Hors cible" : "Changement d’étape"
            content.sound = .default
            let request = UNNotificationRequest(identifier: "iworkout.guide", content: content, trigger: nil)
            Task {
                do { try await UNUserNotificationCenter.current().add(request) }
                catch { soundIssue = error.localizedDescription }
            }
        }
        if voice { CoachVoice.shared.say(message) }
    }
}
