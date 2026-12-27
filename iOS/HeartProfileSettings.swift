import SwiftUI
import iWorkoutShared

/// Zones, FC de repos et FC maximale. Elles ont leur page : placées dans les réglages, un défilement
/// suffisait à en changer une sans le voir, et toute la charge en dépend.
struct HeartProfileSettings: View {
    @Environment(PhoneAppModel.self) private var model

    var body: some View {
        ThemedForm {
            Section {
                StepRow(title: "FC de repos", value: "\(model.settings.restingHeartRateBpm) bpm", identifier: "resting-heart") { step in
                    change { $0.restingHeartRateBpm = min(120, max(40, $0.restingHeartRateBpm + step)) }
                }
                StepRow(title: "FC maximale", value: "\(model.settings.maxHeartRateBpm) bpm", identifier: "max-heart") { step in
                    change { $0.maxHeartRateBpm = min(220, max(120, $0.maxHeartRateBpm + step)) }
                }
                Picker("Sexe", selection: Binding(get: { model.settings.trimpGender }, set: { value in change { $0.trimpGender = value } })) {
                    Text("Homme").tag(TrimpCalculator.Gender.male)
                    Text("Femme").tag(TrimpCalculator.Gender.female)
                }
            } header: {
                Text("Profil")
            } footer: {
                Text("Servent à estimer la charge de tes séances. Les séances déjà analysées gardent leur valeur jusqu’à un nouveau calcul.")
            }
            Section {
                let zones = model.settings.heartRateZones.zones
                // Position dans le tableau : zone.index commence à 1 et ne sert qu'à l'affichage.
                ForEach(Array(zones.enumerated()), id: \.element.index) { position, zone in
                    StepRow(title: "Z\(zone.index) · \(zone.name)", value: range(zones, position), tint: tint(zone.index), identifier: "zone-\(zone.index)") { step in
                        move(position, by: Double(step))
                    }
                }
                Button { Task { await model.recalculate_zones_from_health() } } label: {
                    Label("Reprendre les zones d’Apple", systemImage: "arrow.clockwise").foregroundStyle(IWTheme.accent)
                }
            } header: {
                Text("Zones cardiaques, en battements par minute")
            } footer: {
                Text((model.zoneRecalculationMessage ?? "Les zones d’Apple sont lues dans Santé quand elles existent.") + " Les boutons déplacent la limite haute de chaque zone. La montre reçoit les changements.")
            }
        }
        .navigationTitle("Zones et profil cardiaque").navigationBarTitleDisplayMode(.inline)
    }

    private func range(_ zones: [HeartRateZone], _ position: Int) -> String {
        let high = Int(zones[position].upperBoundBpm)
        return position == 0 ? "jusqu’à \(high)" : "\(Int(zones[position - 1].upperBoundBpm) + 1) à \(high)"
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
    let identifier: String
    let step: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let tint { Circle().fill(tint).frame(width: 10, height: 10).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
                Text(value).font(.headline).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
            }
            Spacer(minLength: 8)
            button("minus", -1)
            button("plus", 1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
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
