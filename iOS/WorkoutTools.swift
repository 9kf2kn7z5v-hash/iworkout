import SwiftUI
import iWorkoutShared

struct WorkoutTools: View {
    let session: RunningSession?
    var body: some View {
        ThemedList {
            if let session {
                Section(tr("Séance du ") + session.startDate.text(date: .abbreviated, time: .shortened)) {
                    NavigationLink { SessionEditorView(session: session) } label: {
                        Label(tr("Modifier, copier ou fusionner"), systemImage: "scissors")
                    }.accessibilityIdentifier("session-editor")
                    NavigationLink { EditedSessionsLibrary(sourceID: session.id) } label: {
                        Label(tr("Versions de cette activité"), systemImage: "doc.on.doc")
                    }
                }
            }
            Section(tr("Préparer")) {
                if let session {
                    NavigationLink { TrainingPlannerView(session: session) } label: {
                        Label(tr("Réutiliser ou comparer la séance"), systemImage: "calendar.badge.clock")
                    }.accessibilityIdentifier("training-planner")
                } else {
                    NavigationLink { TrainingPlannerView(kind: .running) } label: { Label(tr("Préparer une séance de course"), systemImage: "figure.run") }
                        .accessibilityIdentifier("training-planner")
                    NavigationLink { TrainingPlannerView(kind: .strength) } label: { Label(tr("Préparer une séance de musculation"), systemImage: "dumbbell") }
                        .accessibilityIdentifier("strength-planner")
                }
                NavigationLink { RouteWorkshop(session: session) } label: {
                    Label(session == nil ? tr("Parcours et chrono") : tr("Reprendre le parcours et courir contre moi"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }.accessibilityIdentifier("route-workshop")
            }
            Section(tr("Suivre")) {
                NavigationLink { JournalView(session: session) } label: {
                    Label(session == nil ? tr("Journal et bilans") : tr("Annoter cette activité"), systemImage: "book.closed")
                }.accessibilityIdentifier("journal")
                if session == nil {
                    NavigationLink { GearListView() } label: { Label(tr("Chaussures, vélos et accessoires"), systemImage: "shoe.2") }
                        .accessibilityIdentifier("tools-gear")
                } else { comparison }
            }
            if session == nil {
                Section {
                    comparison
                    NavigationLink { MediaPacePage() } label: { Label(tr("Musique et allure"), systemImage: "music.note") }
                    NavigationLink { EditedSessionsLibrary() } label: {
                        Label(tr("Mes séances modifiées"), systemImage: "doc.on.doc")
                    }.accessibilityIdentifier("edited-library")
                } header: { Text(tr("Analyser")) } footer: {
                    Text(tr("Pour découper une séance ou retirer ses arrêts, ouvre-la, puis touche « … » et « Modifier et outils »."))
                }
                Section(tr("Aide")) {
                    NavigationLink { GuideLibrary() } label: { Label(tr("Comprendre mes métriques"), systemImage: "text.book.closed") }
                }
            }
        }
        .navigationTitle(session == nil ? tr("Mes outils") : tr("Outils de séance"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var comparison: some View {
        NavigationLink {
            if let session { SessionComparisonView(initial: [session.id]) } else { SessionComparisonView() }
        } label: {
            Label(session == nil ? tr("Comparer des séances") : tr("Comparer à d’autres séances"), systemImage: "arrow.left.arrow.right")
        }.accessibilityIdentifier("session-comparison")
    }
}

/// Outils les plus utilisés, à un toucher de l'accueil ; le titre ouvre la liste complète.
struct ToolsCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AthleteCard(title: tr("Mes outils"), systemImage: "square.grid.2x2", identifier: "workout-tools") {
            WorkoutTools(session: nil)
        } content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: IWTheme.cardSpacing), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: IWTheme.cardSpacing) {
                shortcut(tr("Préparer une course"), "figure.run", "shortcut-planner") { TrainingPlannerView(kind: .running) }
                shortcut(tr("Préparer une muscu"), "dumbbell", "shortcut-strength") { TrainingPlannerView(kind: .strength) }
                shortcut(tr("Parcours"), "point.topleft.down.to.point.bottomright.curvepath", "shortcut-routes") { RouteWorkshop(session: nil) }
                shortcut(tr("Journal"), "book.closed", "shortcut-journal") { JournalView() }
            }
        }
    }

    private func shortcut<Page: View>(_ title: String, _ symbol: String, _ identifier: String, @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(IWTheme.accent).frame(height: 26)
                Text(title).font(IWTheme.labelMedium()).foregroundStyle(IWTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 3)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(IWTheme.background, in: RoundedRectangle(cornerRadius: IWTheme.tileCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(IWCardPressStyle())
        .accessibilityIdentifier(identifier)
    }
}

struct LiveCourseCard: View {
    let plan: CoursePlan
    let snapshot: LiveSessionSnapshot
    @Environment(PhoneAppModel.self) private var model
    @State private var log = PartnerLog()
    @State private var profile: CourseProfile?
    private var position: CoursePin? {
        guard let lat = snapshot.latitude, let lon = snapshot.longitude else { return nil }
        return CoursePin(lat,lon)
    }
    var body: some View {
        let p = plan.progress(distance: snapshot.distanceMeters,elapsed: snapshot.elapsedActiveSeconds,location: position)
        let unit = model.settings.unitSystem
        SectionCard(title: plan.title, systemImage: "figure.run", tint: IWTheme.accent) {
            if (p.deviation ?? 0) > 50 {
                Label(tr(grouped: "Hors tracé · \(Int(p.deviation ?? 0)) m"),systemImage: "location.slash").foregroundStyle(.orange)
                Text(tr("Comparaison basée sur la distance parcourue.")).font(.caption)
            } else if let cue = p.nextCue { Label(cue, systemImage: "arrow.triangle.turn.up.right.diamond") }
            let lead = p.leadSeconds >= 0
            let time = Formatters.duration_string(seconds: abs(p.leadSeconds))
            Text((lead ? tr("Avance de ") : tr("Retard de ")) + time + tr(" · \(Int(abs(p.leadMeters))) m"))
                .font(.headline).foregroundStyle(lead ? Color.green : Color.orange)
            ProgressView(value: p.along, total: plan.total)
            LabeledContent(tr("Distance restante"), value: unit == .imperial ? Formatters.distance_string_imperial(meters: p.remaining) : Formatters.distance_string(meters: p.remaining))
            if let recent = log.lastKilometer {
                LabeledContent(tr("Dernier kilomètre"), value: (recent >= 0 ? "+" : "−") + "\(Int(abs(recent).rounded())) s")
            }
            if let effort = PartnerEffort(plan, progress: p, elapsed: snapshot.elapsedActiveSeconds, profile: profile) {
                LabeledContent(tr("Effort nécessaire"), value: tr(stored: effort.level.rawValue))
            }
            if let climb = profile?.nextClimb(after: p.along) {
                Label(climb.started ? tr("Sommet dans \(model.units.distance(climb.toSummit)), encore +\(model.units.height(climb.remainingGain))")
                      : tr("Montée dans \(model.units.distance(climb.distance)) : +\(model.units.height(climb.climb.gain)) à \(model.units.number(climb.climb.grade * 100, 1)) %"), systemImage: "mountain.2")
            }
            LabeledContent(tr("Allure cible"), value: Formatters.pace_string(sec_per_km: p.targetPace,unitSystem: unit))
            if let required = p.requiredPace {
                LabeledContent(tr("Pour finir à temps"), value: Formatters.pace_string(sec_per_km: required,unitSystem: unit))
            }
            if let projected = p.projection {
                LabeledContent(tr("Projection à allure moyenne"), value: Formatters.duration_string(seconds: projected))
                if !snapshot.isPaused {
                    LabeledContent(tr("Arrivée estimée"), value: snapshot.timestamp.addingTimeInterval(max(0,projected - snapshot.elapsedActiveSeconds)).text(date: .omitted, time: .shortened))
                }
            }
            if !plan.pins.isEmpty {
                CourseLiveMap(plan: plan, position: position, elapsed: snapshot.elapsedActiveSeconds)
            }
        }
        .onChange(of: snapshot.timestamp, initial: true) { log.add(along: p.along, lead: p.leadSeconds) }
        .onChange(of: snapshot.sessionID) { log = PartnerLog() }
        .task(id: plan) {
            log = PartnerLog()
            let source = plan
            profile = await Task.detached { CourseProfile(source) }.value
        }
    }
}

import MapKit
private struct CourseLiveMap: View {
    let plan: CoursePlan
    let position: CoursePin?
    let elapsed: Double
    var body: some View {
        Map(interactionModes: []) {
            MapPolyline(coordinates: plan.pins.map(\.coordinate)).stroke(.blue,lineWidth: 3)
            if let partner = plan.coordinate(at: plan.position(at: elapsed)) { Marker(tr("Partenaire"), coordinate: partner).tint(.orange) }
            if let position, position.valid { Marker(tr("Moi"), coordinate: position.coordinate).tint(.green) }
        }.frame(height: 230).clipShape(.rect(cornerRadius: 12))
    }
}
