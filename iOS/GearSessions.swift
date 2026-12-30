import SwiftUI
import iWorkoutShared

/// Affecte une paire ou un vélo à plusieurs séances à la fois.
struct GearSessionsView: View {
    let gear: Gear
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var before: Set<UUID> = []
    @State private var selection: Set<UUID> = []
    @State private var sport: String?
    @State private var onlySelected = false
    @State private var isReady = false
    @State private var saving = false
    @State private var failed = false

    private var shown: [RunningSession] {
        model.gear.activities.filter { session in
            session.dataSource != "iworkout-edit" && (sport == nil || Gear.sport(session.activityTypeName) == sport)
                && (!onlySelected || before.contains(SessionJournal.key(session)) || selection.contains(SessionJournal.key(session)))
        }
    }

    var body: some View {
        let shown = self.shown, keys = Set(shown.map(SessionJournal.key))
        ThemedList {
            Section {
                Picker(tr("Sport"), selection: $sport) {
                    Text(tr("Tous")).tag(String?.none)
                    ForEach(Set(model.gear.activities.map { Gear.sport($0.activityTypeName) }).sorted { tr(stored: $0) < tr(stored: $1) }, id: \.self) { Text(tr(stored: $0)).tag(Optional($0)) }
                }
                Toggle(tr("Séances affectées seulement"), isOn: $onlySelected)
                Button(keys.isSubset(of: selection) ? tr("Tout désélectionner") : tr("Tout sélectionner")) {
                    if keys.isSubset(of: selection) { selection.subtract(keys) } else { selection.formUnion(keys) }
                }
                .disabled(keys.isEmpty)
            } footer: { Text(tr(grouped: "\(shown.count) séances affichées, \(selection.intersection(keys).count) affectées.")) }
            Section { ForEach(shown) { row($0) } }
        }
        .navigationTitle(gear.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Enregistrer"), action: save).disabled(selection == before || saving || !isReady).accessibilityIdentifier("gear-sessions-save")
            }
        }
        .onAppear(perform: prepare)
        .alert(tr("Enregistrement impossible"), isPresented: $failed) { Button("OK", role: .cancel) {} } message: { Text(tr("Ta sélection est toujours là. Réessaie dans un instant.")) }
    }

    private func row(_ session: RunningSession) -> some View {
        let key = SessionJournal.key(session), isOn = selection.contains(key)
        let other = gear.kind == .accessory ? nil : model.gear.locker.gear(gear.kind, for: session).flatMap { $0.id == gear.id ? nil : $0.name }
        return Button { if isOn { selection.remove(key) } else { selection.insert(key) } } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isOn ? IWTheme.accent : IWTheme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.name.flatMap { $0.isEmpty || $0.hasPrefix("Importée depuis") ? nil : $0 } ?? tr(stored: session.activityTypeName)).foregroundStyle(IWTheme.textPrimary)
                    Text([session.startDate.text(date: .abbreviated, time: .shortened),
                          session.distanceMeters > 0 ? Formatters.distance_string(meters: session.distanceMeters, unitSystem: model.settings.unitSystem) : nil,
                          other].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("gear-session-row")
    }

    private func prepare() {
        guard !isReady else { return }
        let locker = model.gear.locker
        before = Set(model.gear.activities.filter { locker.includes(gear, in: $0) }.map(SessionJournal.key))
        selection = before
        isReady = true
    }

    private func save() {
        let added = selection.subtracting(before), removed = before.subtracting(selection), id = gear.id, kind = gear.kind
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.gear.update {
                    if kind == .accessory {
                        $0.set_accessory(id, used: true, in: added)
                        $0.set_accessory(id, used: false, in: removed)
                    } else {
                        $0.assign(id, kind: kind, to: added)
                        $0.assign(nil, kind: kind, to: removed)
                    }
                }
                dismiss()
            } catch { failed = true }
        }
    }
}

/// Équipement d'une séance, modifiable depuis sa fiche.
struct SessionGearCard: View {
    let session: RunningSession
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.isPrinted) private var isPrinted

    var body: some View {
        if isPrinted {
            let locker = model.gear.locker
            let names = (Gear.Kind.main.compactMap { locker.gear($0, for: session) } + locker.items.filter { $0.kind == .accessory && $0.parent == nil && locker.uses($0, in: session) }).map(\.name)
            if !names.isEmpty { OverviewPanel { OverviewRow(title: tr("Équipement"), value: names.joined(separator: ", ")) } }
        } else if SessionGearRows.isUseful(session, model.gear.locker) {
            OverviewPanel { SessionGearRows(session: session) }
        }
    }
}

/// Une ligne par type d'équipement utile à cette séance.
struct SessionGearRows: View {
    private enum Slot: Hashable { case automatic, none, gear(UUID) }

    let session: RunningSession
    @Environment(PhoneAppModel.self) private var model
    @State private var failed = false

    private static func kinds(_ session: RunningSession, _ locker: GearLocker) -> [Gear.Kind] {
        guard session.dataSource != "iworkout-edit" else { return [] }
        let sport = Gear.sport(session.activityTypeName)
        return Gear.Kind.main.filter { kind in
            if locker.gear(kind, for: session) != nil { return true }
            guard locker.items.contains(where: { $0.kind == kind && !$0.isArchived }) else { return false }
            return kind == .bike ? Gear.is_cycling(sport) : sport != "Natation"
        }
    }

    /// Accessoires choisis séance par séance ; ceux d'un vélo ou d'une paire suivent tout seuls.
    private static func accessories(_ session: RunningSession, _ locker: GearLocker) -> [Gear] {
        guard session.dataSource != "iworkout-edit" else { return [] }
        return locker.items.filter { $0.kind == .accessory && $0.parent == nil && (!$0.isArchived || locker.uses($0, in: session)) }
    }

    static func isUseful(_ session: RunningSession, _ locker: GearLocker) -> Bool { !kinds(session, locker).isEmpty || !accessories(session, locker).isEmpty }

    var body: some View {
        let accessories = Self.accessories(session, model.gear.locker)
        ForEach(Self.kinds(session, model.gear.locker) + (accessories.isEmpty ? [] : [.accessory]), id: \.self) { kind in
            if kind == .accessory { accessory_row(accessories) } else { row(kind) }
        }
            .alert(tr("Affectation non enregistrée"), isPresented: $failed) { Button("OK", role: .cancel) {} } message: { Text(tr("Réessaie dans un instant.")) }
    }

    private func row(_ kind: Gear.Kind) -> some View {
        let locker = model.gear.locker, current = locker.gear(kind, for: session), choice = locker.choice(kind, key: SessionJournal.key(session))
        let usual = locker.default_gear(kind, sport: Gear.sport(session.activityTypeName), on: session.startDate)
        let slot = Binding<Slot>(get: { choice.map { $0.gear.map(Slot.gear) ?? .none } ?? .automatic }, set: { select($0, kind) })
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                title(kind)
                Spacer(minLength: 8)
                Menu {
                    Picker(kind.title, selection: slot) {
                        Text(usual.map { tr("Par défaut : \($0.name)") } ?? tr("Par défaut : \(kind.none.lowercased())")).tag(Slot.automatic)
                        ForEach(locker.items.filter { $0.kind == kind && (!$0.isArchived || $0.id == current?.id) }) { Text($0.name).tag(Slot.gear($0.id)) }
                        Text(kind.none).tag(Slot.none)
                    }
                } label: { value(current?.name ?? kind.none) }
                .accessibilityLabel(kind.title).accessibilityValue(current?.name ?? kind.none).accessibilityIdentifier("session-gear-" + kind.rawValue)
            }
            if let current { SessionGearWear(gear: current) }
        }
    }

    private func title(_ kind: Gear.Kind) -> some View {
        Label(kind.title, systemImage: kind.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.accent)
    }

    private func value(_ text: String) -> some View {
        HStack(spacing: 5) {
            Text(text).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
        .font(.subheadline).foregroundStyle(IWTheme.textPrimary).frame(minHeight: 32).contentShape(Rectangle())
    }

    private func accessory_row(_ items: [Gear]) -> some View {
        let locker = model.gear.locker, used = items.filter { locker.uses($0, in: session) }.map(\.name).joined(separator: ", ")
        let text = used.isEmpty ? Gear.Kind.accessory.none : used
        return HStack {
            title(.accessory)
            Spacer(minLength: 8)
            Menu {
                ForEach(items) { item in
                    Toggle(item.name, isOn: Binding(get: { locker.uses(item, in: session) }, set: { isOn in
                        let key = SessionJournal.key(session)
                        Task { do { try await model.gear.update { $0.set_accessory(item.id, used: isOn, in: [key]) } } catch { failed = true } }
                    }))
                }
            } label: { value(text) }
                .accessibilityLabel(Gear.Kind.accessory.title).accessibilityValue(text).accessibilityIdentifier("session-gear-accessory")
        }
    }

    private func select(_ slot: Slot, _ kind: Gear.Kind) {
        let key = SessionJournal.key(session)
        Task {
            do {
                try await model.gear.update {
                    switch slot {
                    case .automatic: $0.use_default(kind, for: key)
                    case .none: $0.assign(nil, kind: kind, to: [key])
                    case .gear(let id): $0.assign(id, kind: kind, to: [key])
                    }
                }
            } catch { failed = true }
        }
    }
}
