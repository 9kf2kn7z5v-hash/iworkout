import SwiftUI
import iWorkoutShared

/// Zones, FC de repos et FC maximale. Elles ont leur page : placées dans les réglages, un défilement
/// suffisait à en changer une sans le voir, et toute la charge en dépend.
struct HeartProfileSettings: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedForm {
            Section {
                Toggle(tr("Suivre mes mesures"), isOn: Binding(get: { !manual }, set: { model.set_manual_heart_profile(!$0) }))
                    .accessibilityIdentifier("heart-automatic")
                StepRow(title: tr("FC de repos"), value: "\(model.settings.restingHeartRateBpm) bpm", note: restingNote, identifier: "resting-heart", isFixed: !manual) { step in
                    change { $0.restingHeartRateBpm = min(120, max(30, $0.restingHeartRateBpm + step)) }
                }
                StepRow(title: tr("FC maximale"), value: "\(model.settings.maxHeartRateBpm) bpm", note: maximumNote, identifier: "max-heart", isFixed: !manual) { step in
                    change { $0.maxHeartRateBpm = min(220, max(120, $0.maxHeartRateBpm + step)) }
                }
                if !manual, case .measured(_, let session, _) = model.digests.heartProfile?.maximum {
                    NavigationLink(tr("Voir la séance de cette FC maximale")) { DigestDestination(id: session) }
                }
            } header: {
                Text(tr("Fréquence cardiaque"))
            } footer: {
                Text(tr(grouped: "Servent à estimer la charge de tes séances, recalculée quand elles changent. \(manual ? tr("Tu les règles toi-même.") : tr("Elles suivent tes mesures. Désactive l’option pour les régler toi-même."))"))
            }
            Section {
                let zones = model.settings.heartRateZones.zones
                // Position dans le tableau : zone.index commence à 1 et ne sert qu'à l'affichage.
                ForEach(Array(zones.enumerated()), id: \.element.index) { position, zone in
                    StepRow(title: "Z\(zone.index) · \(zone.title)", value: range(zones, position), tint: tint(zone.index), identifier: "zone-\(zone.index)") { step in
                        move(position, by: Double(step))
                    }
                }
                Button { Task { await model.recalculate_zones_from_health() } } label: {
                    Label(tr("Reprendre les zones d’Apple"), systemImage: "arrow.clockwise").foregroundStyle(IWTheme.accent)
                }
            } header: {
                Text(tr("Zones cardiaques, en battements par minute"))
            } footer: {
                Text((model.zoneRecalculationMessage ?? tr("Les zones d’Apple sont lues dans Santé quand elles existent.")) + tr(" Les boutons déplacent la limite haute de chaque zone. La montre reçoit les changements."))
            }
        }
        .navigationTitle(tr("Zones et profil cardiaque")).navigationBarTitleDisplayMode(.inline)
    }

    private var manual: Bool { model.settings.manualHeartProfile == true }

    /// D'où vient la valeur affichée. Une valeur par défaut est annoncée comme telle.
    private var restingNote: String? {
        guard !manual else { return nil }
        if let resting = model.digests.heartProfile?.resting { return tr("Médiane de \(resting.days) jours mesurés par ta montre, sur les 28 derniers") }
        return model.digests.isReading || model.digests.athlete == nil ? tr("Lecture de tes mesures…") : tr("Pas encore assez de mesures dans Santé : dernière valeur connue")
    }

    private var maximumNote: String? {
        guard !manual else { return nil }
        switch model.digests.heartProfile?.maximum {
        case .measured(_, _, let date)?:
            return tr("Tenue 30 secondes dans ta séance du \(date.formatted(.dateTime.locale(.app).day().month(.wide).year()))")
        case .age(_, let years, let highest)?:
            return tr("Estimée d’après ton âge, \(years) ans") + (highest.map { tr(" : tes séances ne dépassent pas \($0) bpm") } ?? "")
        case nil:
            return model.digests.isReading || model.digests.athlete == nil ? tr("Lecture de tes séances…") : tr("Aucune séance assez intense : dernière valeur connue")
        }
    }

    private func range(_ zones: [HeartRateZone], _ position: Int) -> String {
        let high = Int(zones[position].upperBoundBpm)
        return position == 0 ? tr("jusqu’à \(high)") : tr("\(Int(zones[position - 1].upperBoundBpm) + 1) à \(high)")
    }

    private func tint(_ index: Int) -> Color {
        IWTheme.zoneColors[min(max(index - 1, 0), IWTheme.zoneColors.count - 1)]
    }

    private func change(_ mutation: (inout AppSettings) -> Void) {
        var settings = model.settings
        mutation(&settings)
        if settings != model.settings { model.save_settings(settings) }
    }

    /// Déplace la limite haute d'une zone sans dépasser ses voisines.
    private func move(_ position: Int, by step: Double) {
        change { settings in
            var zones = settings.heartRateZones.zones
            var target = min(250, max(50, zones[position].upperBoundBpm + step))
            if position > 0 { target = max(target, zones[position - 1].upperBoundBpm + 1) }
            if position < zones.count - 1 { target = min(target, zones[position + 1].upperBoundBpm - 1) }
            zones[position].upperBoundBpm = target
            settings.heartRateZones = HeartRateZones(zones: zones)
        }
    }
}

/// Réglage au pas de un, avec deux grands boutons. Rester appuyé répète.
private struct StepRow: View {
    let title: String
    let value: String
    var tint: Color? = nil
    var note: String? = nil
    let identifier: String
    /// Valeur mesurée : elle se lit, elle ne se règle pas.
    var isFixed = false
    let step: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let tint { Circle().fill(tint).frame(width: 10, height: 10).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                Text(value).font(.headline).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                if let note { Text(note).font(.caption).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if !isFixed {
                button("minus", -1)
                button("plus", 1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, note].compactMap { $0 }.joined(separator: ". "))
        .accessibilityAdjustableAction { if !isFixed { step($0 == .increment ? 1 : -1) } }
        .accessibilityIdentifier(identifier)
    }

    private func button(_ symbol: String, _ direction: Int) -> some View {
        Button { step(direction) } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(IWTheme.accent)
                .frame(width: 40, height: 40)
                .background(IWTheme.accent.opacity(0.14), in: Circle())
                .frame(minWidth: IWTheme.touchTarget, minHeight: IWTheme.touchTarget)
                .contentShape(Rectangle())
        }
        // Sans style propre, toucher la ligne déclencherait les deux boutons.
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
    }
}
