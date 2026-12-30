import SwiftUI
import iWorkoutShared

/// Face au partenaire : l'écart d'abord, puis ce qu'il faut faire et ce qui arrive sur le parcours.
struct PartnerPanel: View {
    let plan: CoursePlan
    let progress: CoursePlan.Progress
    let profile: CourseProfile?
    let lastKilometer: Double?
    let elapsed: Double
    let offCourse: Bool

    private var ahead: Bool { progress.leadSeconds >= 0 }
    private var tint: Color { ahead ? WatchTheme.lime : .orange }
    private var effort: PartnerEffort? { PartnerEffort(plan, progress: progress, elapsed: elapsed, profile: profile) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(offCourse ? tr("Hors tracé") : plan.title)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(offCourse ? Color.orange : Color.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text((ahead ? "+" : "−") + Formatters.duration_string(seconds: abs(progress.leadSeconds)))
                    .font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(tint)
                VStack(alignment: .leading, spacing: -2) {
                    Text(ahead ? tr("avance") : tr("retard"))
                    Text("\(Int(abs(progress.leadMeters).rounded())) m")
                }.font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr(grouped: "\(ahead ? tr("Avance") : tr("Retard")) de \(Formatters.duration_string(seconds: abs(progress.leadSeconds))), \(Int(abs(progress.leadMeters).rounded())) mètres"))
            track
            row(remaining, "flag.checkered")
            if let lastKilometer {
                let gain = lastKilometer >= 0
                row(tr("Dernier km \(gain ? "+" : "−")\(Int(abs(lastKilometer).rounded())) s"), gain ? "arrow.up.right" : "arrow.down.right", gain ? WatchTheme.lime : .orange)
            }
            if let effort { row(advice(effort), "speedometer", effort.level == .hard || effort.level == .unlikely ? .orange : .white) }
            if let next { row(next.0, next.1, .yellow) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Coureur en vert, partenaire en orange.
    private var track: some View {
        GeometryReader { area in
            let mine = progress.along / plan.total, other = min(1, max(0, plan.position(at: elapsed) / plan.total))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18)).frame(height: 5)
                Capsule().fill(WatchTheme.lime).frame(width: max(5, area.size.width * mine), height: 5)
                Circle().fill(.orange).stroke(.black, lineWidth: 1.5).frame(width: 11, height: 11).offset(x: (area.size.width - 11) * other)
            }.frame(maxHeight: .infinity)
        }
        .frame(height: 12).accessibilityHidden(true)
    }

    private var remaining: String {
        let left = tr("Reste ") + Formatters.distance_string(meters: progress.remaining)
        guard let end = progress.projection else { return left }
        return left + " · " + Date().addingTimeInterval(max(0, end - elapsed)).text(date: .omitted, time: .shortened)
    }

    private func advice(_ effort: PartnerEffort) -> String {
        guard effort.level != .unlikely, let pace = progress.requiredPace else { return tr("Objectif hors de portée") }
        return (effort.level == .easy ? tr("Il suffit de ") : tr("À tenir ")) + Formatters.pace_string(sec_per_km: pace)
    }

    /// Changement de direction, sinon montée proche.
    private var next: (String, String)? {
        if offCourse { return (tr("Rejoins le tracé, \(Int(progress.deviation ?? 0)) m"), "location.slash") }
        if let cue = progress.nextCue, let meters = Int(cue.prefix(while: \.isNumber)), meters < 300 { return (cue, "arrow.triangle.turn.up.right.diamond.fill") }
        guard let climb = profile?.nextClimb(after: progress.along) else { return nil }
        if climb.started { return (tr("Sommet \(Int(climb.toSummit)) m · +\(Int(climb.remainingGain)) m"), "mountain.2.fill") }
        guard climb.distance <= 2_000 else { return nil }
        return (tr("Côte dans \(Int(climb.distance)) m · \(Formatters.number_string(climb.climb.grade * 100, decimals: 0)) %"), "mountain.2.fill")
    }

    private func row(_ text: String, _ symbol: String, _ color: Color = .white) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 18)
            Text(text).font(.system(size: 15, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.foregroundStyle(color)
    }
}

/// Retour au départ, à vol d'oiseau : la flèche se lit par rapport à la direction de course.
struct WayBackBadge: View {
    @Environment(WorkoutEngine.self) private var engine

    var body: some View {
        let points = engine.currentSession?.gpsPoints ?? []
        if let start = points.first(where: { $0.hasValidCoordinate && (0...50).contains($0.horizontalAccuracy) }), let here = engine.liveMetrics.lastPosition ?? points.last,
           let way = WayBack(from: CoursePin(here.latitude, here.longitude), to: CoursePin(start.latitude, start.longitude)) {
            let heading = engine.direction.headingDegrees
            HStack(spacing: 5) {
                Image(systemName: heading == nil ? "house.fill" : "arrow.up").font(.system(size: 13, weight: .heavy)).rotationEffect(.degrees(heading.map { way.bearing - $0 } ?? 0))
                Text(tr("Départ à ") + Formatters.distance_string(meters: way.meters)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 10).frame(height: 26).background(.black.opacity(0.72), in: Capsule()).offset(y: 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr(grouped: "Départ à \(Formatters.distance_string(meters: way.meters)) à vol d’oiseau"))
        }
    }
}
