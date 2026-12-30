import PhotosUI
import SwiftUI
import iWorkoutShared

/// Chaussures et vélos, ouverts depuis les réglages.
struct GearListView: View {
    @Environment(PhoneAppModel.self) private var model
    @State private var adding: Gear.Kind?

    var body: some View {
        let items = model.gear.locker.items
        ThemedList {
            if let issue = model.gear.issue {
                Section {
                    Text(issue)
                    Button(tr("Réessayer")) { Task { await model.gear.reload() } }
                }
            }
            ForEach(Gear.Kind.allCases, id: \.self) { kind in
                Section(kind.plural) {
                    ForEach(items.filter { $0.kind == kind && !$0.isArchived }) { row($0) }
                    Button { adding = kind } label: { Label(kind.add, systemImage: "plus.circle") }
                        .disabled(!model.gear.isLoaded)
                        .accessibilityIdentifier("gear-add-" + kind.rawValue)
                }
            }
            let archived = items.filter(\.isArchived)
            if !archived.isEmpty { Section(tr("Archives")) { ForEach(archived) { row($0) } } }
            if !items.isEmpty, !model.statistics_catalog_loaded {
                Section {} footer: { Text(tr("Kilométrage partiel : l’historique de Santé n’est pas encore lu.")) }
            }
        }
        .navigationTitle(tr("Équipement"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if !model.gear.isLoaded { await model.gear.reload() } }
        .sheet(item: $adding) { GearForm(gear: Gear(kind: $0, startDate: Date())) }
    }

    private func row(_ gear: Gear) -> some View {
        NavigationLink { GearDetailView(id: gear.id) } label: { GearRow(gear: gear) }
            .accessibilityIdentifier("gear-row")
    }
}

extension Gear.Kind: @retroactive Identifiable { public var id: String { rawValue } }

private struct GearRow: View {
    let gear: Gear
    var showsParent = true
    @Environment(PhoneAppModel.self) private var model
    @State private var photo: SessionPhoto?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let photo { PhotoThumbnail(photo: photo) } else {
                    Image(systemName: gear.kind.symbol).font(.title3).foregroundStyle(IWTheme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(IWTheme.accent.opacity(0.12), in: .rect(cornerRadius: 12))
                }
            }
            .frame(width: 48, height: 48).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(gear.name).font(.body.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
                if showsParent, let parent = gear.parent.flatMap(model.gear.locker.item) {
                    Text(tr(grouped: "Sur \(parent.name)")).font(.footnote).foregroundStyle(IWTheme.textSecondary)
                }
                GearWear(gear: gear, usage: model.gear.used(gear), units: model.settings.unitSystem)
            }
        }
        .padding(.vertical, 3)
        .task(id: model.gear.locker) { photo = await SessionPhotoStore.gear.photos(gear.id).first }
    }
}

/// Usage, et part de la limite déjà consommée.
private struct GearWear: View {
    let gear: Gear
    let usage: GearLocker.Usage
    let units: UnitSystem

    var body: some View {
        if let wear = gear.wear(usage) {
            let limit = wear.limit, used = wear.used
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: min(wear.share, 1)).tint(gear.isArchived ? IWTheme.textSecondary : wear.tint)
                ViewThatFits(in: .horizontal) {
                    HStack { total(used, limit); Spacer(minLength: 8); left(used, limit) }
                    VStack(alignment: .leading) { total(used, limit); left(used, limit) }
                }
                .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(usage.meters > 0 || gear.kind != .accessory ? GearText.distance(usage.meters, units) : GearText.amount(Double(usage.count), .sessions, units)).font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
        }
    }

    private func total(_ used: Double, _ limit: Gear.Limit) -> some View { Text(tr(grouped: "\(GearText.amount(used, limit.unit, units)) sur \(GearText.amount(limit.value, limit.unit, units))")) }
    @ViewBuilder private func left(_ used: Double, _ limit: Gear.Limit) -> some View {
        if gear.isArchived { EmptyView() }
        else if used < limit.value {
            Group {
                if limit.unit == .months, let date = gear.due_date() { Text(tr(grouped: "jusqu’au \(date.text(date: .abbreviated, time: .omitted))")) }
                else { Text(tr(grouped: "reste \(GearText.amount((limit.value - used).rounded(.up), limit.unit, units))")) }
            }
            .lineLimit(1).fixedSize()
        }
        else { Label(tr("Limite atteinte"), systemImage: "exclamationmark.triangle.fill").labelStyle(.titleOnly).lineLimit(1).fixedSize().foregroundStyle(.red) }
    }
}

extension Gear.Wear {
    var tint: Color { share >= 1 ? .red : share >= 0.85 ? .orange : IWTheme.accent }
    /// Arrondi vers le bas : 100 % n'apparaît qu'une fois la limite atteinte.
    var percent: String { tr("\(Int((share * 100).rounded(.down))) %") }

    /// « 412 / 800 km »
    func ratio(_ units: UnitSystem) -> String {
        guard limit.unit == .distance else { return "\(Int(used.rounded(.down))) / \(GearText.amount(limit.value, limit.unit, units))" }
        return "\(GearText.distance(used, units).replacingOccurrences(of: " " + GearText.unit(units), with: "")) / \(GearText.distance(limit.value, units))"
    }
}

/// Usure de l'équipement d'une séance ; un appui ouvre sa fiche complète.
struct SessionGearWear: View {
    let gear: Gear
    @Environment(PhoneAppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        let usage = model.gear.used(gear), units = model.settings.unitSystem, wear = gear.wear(usage)
        Button { isOpen = true } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    if let wear { ProgressView(value: min(wear.share, 1)).tint(gear.isArchived ? IWTheme.textSecondary : wear.tint) }
                    HStack {
                        Text(wear?.ratio(units) ?? GearText.distance(usage.meters, units))
                        Spacer(minLength: 8)
                        Text(wear.map { tr("\($0.percent) d’usure") } ?? tr("Aucune limite"))
                    }
                    .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(IWTheme.textSecondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Ouvre le détail de l’usure"))
        .accessibilityIdentifier("session-gear-wear-" + gear.kind.rawValue)
        .sheet(isPresented: $isOpen) {
            NavigationStack {
                GearDetailView(id: gear.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer")) { isOpen = false } } }
            }
        }
    }
}

struct GearDetailView: View {
    let id: UUID
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var photos: [SessionPhoto] = []
    @State private var opened: SessionPhoto?
    @State private var editing = false
    @State private var confirmsRemoval = false
    @State private var confirmsReset = false
    @State private var addsPart = false
    @State private var failure: String?

    var body: some View {
        Group {
            if let gear = model.gear.locker.item(id) { page(gear) } else { ContentUnavailableView(tr("Équipement supprimé"), systemImage: "shoe.2") }
        }
        .alert(tr("Action impossible"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private func page(_ gear: Gear) -> some View {
        let usage = model.gear.used(gear), units = model.settings.unitSystem, wear = gear.wear(usage)
        let parts = model.gear.locker.attached(to: id), headline = gear.limit?.unit ?? (usage.meters > 0 || gear.kind != .accessory ? .distance : .sessions)
        return ThemedList {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wear?.ratio(units) ?? GearText.amount(gear.used(usage, unit: headline), headline, units)).font(.system(.largeTitle, design: IWTheme.numbers).weight(.semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(IWTheme.textPrimary).accessibilityIdentifier("gear-distance")
                    if let wear { wear_summary(gear, wear, units) }
                    if !photos.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(photos) { photo in
                                Button { opened = photo } label: { PhotoThumbnail(photo: photo).frame(width: 130, height: 130) }.buttonStyle(.plain)
                                    .accessibilityLabel(tr("Photo"))
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                if let wear {
                    if let average = wear.perSession {
                        MetricRow(tr("Moyenne par séance"), value: wear.limit.unit == .distance ? Formatters.number_string(average / GearText.factor(units), decimals: 1) + " " + GearText.unit(units)
                                       : Formatters.duration_string(seconds: average * 3_600))
                    }
                    if !gear.isArchived, wear.left > 0 {
                        if let count = wear.sessionsLeft { MetricRow(tr("Séances restantes"), value: tr("environ \(count)")) }
                        if let date = wear.expected {
                            LabeledContent(wear.limit.unit == .months ? tr("Échéance") : tr("Limite atteinte vers"), value: wear.limit.unit == .months ? date.text(date: .long, time: .omitted) : date.formatted(.dateTime.locale(.app).month(.wide).year()))
                        }
                    }
                } else if !gear.isArchived {
                    Button { editing = true } label: { Label(tr("Fixer une limite"), systemImage: "gauge.with.dots.needle.67percent") }.accessibilityIdentifier("gear-set-limit")
                }
            } footer: {
                if !model.statistics_catalog_loaded { Text(tr("Kilométrage partiel : l’historique de Santé n’est pas encore lu.")) }
                else if wear == nil, !gear.isArchived { Text(tr("Avec une limite, l’app calcule l’usure et ce qu’il reste.")) }
                else if wear?.expected != nil, wear?.limit.unit != .months, !gear.isArchived { Text(tr("Estimations au rythme tenu depuis le début d’utilisation.")) }
            }
            Section {
                if let start = gear.startDate { MetricRow(tr("Début d’utilisation"), value: start.text(date: .long, time: .omitted)) }
                if gear.initialMeters > 0 { MetricRow(tr("Kilométrage initial"), value: GearText.distance(gear.initialMeters, units)) }
                if let parent = gear.parent.flatMap(model.gear.locker.item) { MetricRow(tr("Rattaché à"), value: parent.name) }
                if gear.label != nil, !gear.product.isEmpty { MetricRow(tr("Modèle"), value: gear.product) }
                if usage.meters > 0, headline != .distance { MetricRow(tr("Distance"), value: GearText.distance(usage.meters, units)) }
                MetricRow(tr("Séances"), value: "\(usage.count)")
                if usage.seconds > 0 { MetricRow(tr("Durée"), value: Formatters.duration_string(seconds: usage.seconds)) }
                if let last = usage.lastDate { MetricRow(tr("Dernière séance"), value: last.text(date: .abbreviated, time: .omitted)) }
                if !gear.defaultSports.isEmpty { MetricRow(tr("Par défaut pour"), value: gear.defaultSports.sorted().joined(separator: ", ")) }
                if let date = gear.archivedAt, date > .distantPast { MetricRow(tr("Archivé le"), value: date.text(date: .long, time: .omitted)) }
            }
            if gear.kind != .accessory {
                Section(gear.kind == .bike ? tr("Pièces et entretien") : tr("Accessoires de cette paire")) {
                    ForEach(parts) { part in
                        NavigationLink { GearDetailView(id: part.id) } label: { GearRow(gear: part, showsParent: false) }.accessibilityIdentifier("gear-part")
                    }
                    if !gear.isArchived {
                        Button { addsPart = true } label: { Label(gear.kind == .bike ? tr("Ajouter une pièce") : tr("Ajouter un accessoire"), systemImage: "plus.circle") }
                            .accessibilityIdentifier("gear-add-part")
                    }
                }
            }
            if !gear.replacements.isEmpty {
                Section(tr("Remises à zéro")) {
                    ForEach(gear.replacements.reversed(), id: \.self) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.date.text(date: .long, time: .omitted)).foregroundStyle(IWTheme.textPrimary)
                            Text([item.meters > 0 ? GearText.distance(item.meters, units) : nil, GearText.amount(Double(item.count), .sessions, units),
                                  item.from.map { tr("depuis le \($0.text(date: .abbreviated, time: .omitted))") }].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
                        }
                    }
                }
            }
            if !gear.notes.isEmpty { Section(tr("Notes")) { Text(gear.notes).textSelection(.enabled) } }
            if gear.kind == .accessory, !gear.isArchived {
                Section {
                    Button(tr("Remplacé ou entretenu"), systemImage: "arrow.counterclockwise") { confirmsReset = true }.accessibilityIdentifier("gear-reset")
                } footer: { Text(tr("Remet le compteur à zéro à partir de maintenant et garde l’usage passé dans l’historique.")) }
            }
            Section {
                if gear.parent == nil {
                    NavigationLink { GearSessionsView(gear: gear) } label: { Label(tr("Affecter à des séances"), systemImage: "checklist") }
                        .accessibilityIdentifier("gear-sessions")
                }
                Button(gear.isArchived ? tr("Réactiver") : tr("Archiver"), systemImage: gear.isArchived ? "arrow.uturn.backward" : "archivebox") {
                    let restores = gear.isArchived
                    change { if restores { $0.restore(id) } else { $0.archive(id) } }
                }
                .accessibilityIdentifier("gear-archive")
                Button(tr("Supprimer"), systemImage: "trash", role: .destructive) { confirmsRemoval = true }.foregroundStyle(.red)
            } footer: {
                Text(gear.isArchived ? tr("Archivé : le kilométrage et les séances sont conservés.") : tr("Archiver conserve le kilométrage et les séances, mais arrête l’affectation automatique."))
            }
        }
        .navigationTitle(gear.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button(tr("Modifier")) { editing = true }.accessibilityIdentifier("gear-edit") } }
        .task(id: editing) { photos = await SessionPhotoStore.gear.photos(id) }
        .sheet(isPresented: $editing) { GearForm(gear: gear) }
        .sheet(isPresented: $addsPart) { GearForm(gear: .part(of: id)) }
        .confirmationDialog(tr(grouped: "Remettre « \(gear.name) » à zéro ?"), isPresented: $confirmsReset, titleVisibility: .visible) {
            Button(tr("Remettre à zéro")) { change { $0.replace(id, usage: usage) } }.accessibilityIdentifier("gear-reset-confirm")
            Button(tr("Annuler"), role: .cancel) {}
        }
        .fullScreenCover(item: $opened) { photo in
            PhotoViewer(photos: photos, selection: photo.id) { removed in
                try await SessionPhotoStore.gear.remove(removed)
                photos = await SessionPhotoStore.gear.photos(id)
            }
        }
        .confirmationDialog(tr(grouped: "Supprimer « \(gear.name) » ?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button(tr("Supprimer"), role: .destructive) {
                let gone = [id] + parts.map(\.id)
                change(then: {
                    for item in gone { for photo in await SessionPhotoStore.gear.photos(item) { try? await SessionPhotoStore.gear.remove(photo) } }
                    dismiss()
                }) { $0.remove(id) }
            }
            Button(tr("Annuler"), role: .cancel) {}
        } message: { Text((parts.isEmpty ? "" : tr("Ses accessoires seront supprimés aussi. ")) + tr("Son kilométrage, ses notes et ses photos seront perdus. Tes séances restent. Pour garder l’historique, archive plutôt.")) }
    }

    private func wear_summary(_ gear: Gear, _ wear: Gear.Wear, _ units: UnitSystem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: min(wear.share, 1)).tint(gear.isArchived ? IWTheme.textSecondary : wear.tint)
            HStack {
                Text(tr(grouped: "\(wear.percent) d’usure")).foregroundStyle(IWTheme.textPrimary)
                Spacer(minLength: 8)
                if wear.left > 0 { Text(tr(grouped: "reste \(GearText.amount(wear.left.rounded(.up), wear.limit.unit, units))")).foregroundStyle(IWTheme.textSecondary) }
                else { Text(tr("Limite atteinte")).foregroundStyle(.red) }
            }
            .font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("gear-wear")
    }

    private func change(then finish: @escaping @MainActor () async -> Void = {}, _ change: @escaping @Sendable (inout GearLocker) -> Void) {
        Task {
            do {
                try await model.gear.update(change)
                await finish()
            } catch { failure = error.localizedDescription }
        }
    }
}

private extension Gear {
    static func part(of id: UUID) -> Gear {
        var gear = Gear(kind: .accessory, startDate: Date())
        gear.parent = id
        return gear
    }
}

/// Ajout ou modification d'une paire, d'un vélo ou d'un accessoire.
struct GearForm: View {
    private struct NewPhoto: Identifiable {
        let id = UUID()
        let data: Data
        let image: UIImage
    }
    private enum Field { case label, brand, model, initial, limit, notes }
    private static let photoLimit = 2

    @State var gear: Gear
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var sports: Set<String> = []
    @State private var initial = ""
    @State private var limit = ""
    @State private var limitUnit = Gear.Limit.Unit.distance
    @State private var kept: [SessionPhoto] = []
    @State private var removed: [SessionPhoto] = []
    @State private var added: [NewPhoto] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var isReady = false
    @State private var saving = false
    @State private var problem: String?
    @State private var lacksNotifications = false
    @FocusState private var focus: Field?

    private var units: UnitSystem { model.settings.unitSystem }
    private var unit: String { GearText.unit(units) }
    private var isNew: Bool { model.gear.locker.item(gear.id) == nil }

    var body: some View {
        NavigationStack {
            ThemedForm {
                if gear.kind == .accessory { accessory_section }
                Section {
                    HStack {
                        TextField(gear.kind == .accessory ? tr("Marque (facultatif)") : tr("Marque"), text: $gear.brand).textInputAutocapitalization(.words).autocorrectionDisabled().focused($focus, equals: .brand).accessibilityIdentifier("gear-brand")
                        if !gear.kind.brands.isEmpty { Menu {
                            ForEach(gear.kind.brands, id: \.self) { brand in Button(brand) { gear.brand = brand } }
                        } label: { Image(systemName: "chevron.up.chevron.down").frame(minWidth: 44, minHeight: 32, alignment: .trailing).contentShape(Rectangle()) }
                            .accessibilityLabel(tr("Choisir une marque"))
                        }
                    }
                    TextField(gear.kind == .accessory ? tr("Modèle (facultatif)") : tr("Modèle"), text: $gear.model).autocorrectionDisabled().focused($focus, equals: .model).accessibilityIdentifier("gear-model")
                    DatePicker(tr("Début d’utilisation"), selection: Binding(get: { gear.startDate ?? Date() }, set: { gear.startDate = $0 }),
                               in: ...Date(), displayedComponents: .date)
                }
                Section {
                    field(tr("Kilométrage initial"), $initial, "0", .initial).accessibilityIdentifier("gear-initial")
                    field(tr("Limite"), $limit, tr("Aucune"), .limit, unit: GearText.unit(limitUnit, units)).accessibilityIdentifier("gear-limit")
                    Picker(tr("Limite en"), selection: $limitUnit) {
                        ForEach(Gear.Limit.Unit.allCases, id: \.self) { Text(GearText.unit($0, units)).tag($0) }
                    }
                    .accessibilityIdentifier("gear-limit-unit")
                } header: { Text(tr("Usage")) } footer: {
                    Text(tr("Le kilométrage initial est facultatif. Une notification t’avertit quand la limite est atteinte."))
                }
                if gear.parent == nil { sport_section }
                Section(tr("Notes")) {
                    TextField(tr("Taille, pointure, réglages, entretien…"), text: $gear.notes, axis: .vertical).lineLimit(3...10).focused($focus, equals: .notes).accessibilityIdentifier("gear-notes")
                }
                photo_section
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
            }
            .navigationTitle(isNew ? gear.kind.new : tr("Modifier"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Annuler")) { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(tr("Terminé")) { focus = nil }.accessibilityIdentifier("gear-keyboard-done")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Enregistrer"), action: save).disabled(saving || !isReady || trimmed(gear.kind == .accessory ? gear.label ?? "" : gear.brand + gear.model).isEmpty).accessibilityIdentifier("gear-save")
                }
            }
            .task { await prepare() }
            .onChange(of: picked) { _, items in if !items.isEmpty { add(items) } }
            .alert(tr("Notifications désactivées"), isPresented: $lacksNotifications) {
                Button(tr("Ouvrir Réglages")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    dismiss()
                }
                Button(tr("Plus tard"), role: .cancel) { dismiss() }
            } message: { Text(tr("L’équipement est enregistré. Autorise les notifications d’iWorkout pour être averti à la limite.")) }
        }
        .interactiveDismissDisabled(saving)
    }

    private func field(_ title: String, _ text: Binding<String>, _ prompt: String, _ target: Field, unit: String? = nil) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, text: text, prompt: Text(prompt)).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().focused($focus, equals: target)
                Text(unit ?? self.unit).foregroundStyle(IWTheme.textSecondary)
            }
        }
    }

    private var accessory_section: some View {
        let parents = model.gear.locker.items.filter { $0.kind != .accessory && (!$0.isArchived || $0.id == gear.parent) }
        return Section {
            HStack {
                TextField(tr("Nom"), text: Binding(get: { gear.label ?? "" }, set: { gear.label = $0 })).focused($focus, equals: .label).accessibilityIdentifier("gear-label")
                Menu {
                    ForEach(GearSuggestion.list(for: gear.parent.flatMap(model.gear.locker.item)?.kind), id: \.self) { item in
                        Button(item.name) { choose(item) }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down").frame(minWidth: 44, minHeight: 32, alignment: .trailing).contentShape(Rectangle()) }
                    .accessibilityLabel(tr("Choisir un accessoire")).accessibilityIdentifier("gear-suggestions")
            }
            Picker(tr("Rattaché à"), selection: $gear.parent) {
                Text(tr("Rien")).tag(UUID?.none)
                ForEach(parents) { Text($0.name).tag(Optional($0.id)) }
            }
            .accessibilityIdentifier("gear-parent")
        } footer: { Text(tr("Rattaché à un vélo ou à une paire, il est compté automatiquement avec ses séances depuis la date de début. Les limites proposées sont indicatives.")) }
    }

    private func choose(_ item: GearSuggestion) {
        focus = nil
        gear.label = item.name
        guard isNew, let value = item.limit else { return }
        limitUnit = value.unit
        limit = text(value)
    }

    private func text(_ limit: Gear.Limit) -> String { Self.text(limit.unit == .distance ? limit.value / GearText.factor(units) : limit.value) }
    private static func text(_ value: Double) -> String { Formatters.number_string(value, decimals: abs(value - value.rounded()) < 0.005 ? 0 : 2) }

    @ViewBuilder private var sport_section: some View {
        Section {
            if gear.isArchived {
                Text(tr("Réactive cet équipement pour l’utiliser par défaut.")).foregroundStyle(IWTheme.textSecondary)
            } else {
                let options = model.gear.sports(gear.kind)
                ForEach(options + sports.subtracting(options).sorted(), id: \.self) { sport in
                    Toggle(isOn: Binding(get: { sports.contains(sport) }, set: { isOn in
                        // Sans cela, iOS ressort le clavier sous le doigt.
                        focus = nil
                        if isOn { sports.insert(sport) } else { sports.remove(sport) }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr(stored: sport))
                            if let other = model.gear.locker.holder(gear.kind, sport: sport, besides: gear.id) {
                                Text(tr(grouped: "Actuellement : \(other.name)")).font(.caption).foregroundStyle(IWTheme.textSecondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("gear-sport-" + sport)
                }
            }
        } header: { Text(tr("Utilisation par défaut")) } footer: {
            Text(tr("Les séances de ces sports sont comptées automatiquement depuis la date de début. Décocher un sport garde les kilomètres déjà comptés. Tu peux toujours choisir un autre équipement sur une séance."))
        }
    }

    private var photo_section: some View {
        Section {
            if !kept.isEmpty || !added.isEmpty {
                HStack(spacing: 12) {
                    ForEach(kept) { photo in
                        removable { kept.removeAll { $0 == photo }; removed.append(photo) } content: { PhotoThumbnail(photo: photo) }
                    }
                    ForEach(added) { photo in
                        removable { added.removeAll { $0.id == photo.id } } content: {
                            Image(uiImage: photo.image).resizable().scaledToFill().frame(width: 110, height: 110).clipShape(.rect(cornerRadius: 12))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            let room = Self.photoLimit - kept.count - added.count
            if room > 0 {
                PhotosPicker(selection: $picked, maxSelectionCount: room, matching: .images) { Label(tr("Ajouter une photo"), systemImage: "photo.badge.plus") }
                    .accessibilityIdentifier("gear-photo-add")
            }
        } header: { Text(tr("Photos")) } footer: { Text(tr("Deux photos au maximum.")) }
    }

    private func removable(_ remove: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        content().frame(width: 110, height: 110)
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6)).padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless).accessibilityLabel(tr("Retirer la photo"))
            }
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func prepare() async {
        guard !isReady else { return }
        sports = gear.defaultSports
        if gear.initialMeters > 0 { initial = Self.text(gear.initialMeters / GearText.factor(units)) }
        if let value = gear.limit {
            limit = text(value)
            limitUnit = value.unit
        }
        kept = await SessionPhotoStore.gear.photos(gear.id)
        isReady = true
    }

    private func add(_ items: [PhotosPickerItem]) {
        Task {
            var missed = false
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self), let image = await SessionPhotoStore.preview(data, side: 420) {
                    if kept.count + added.count < Self.photoLimit { added.append(NewPhoto(data: data, image: image)) }
                } else { missed = true }
            }
            picked = []
            problem = missed ? tr("Une photo n’a pas pu être lue.") : nil
        }
    }

    /// Nil si le texte n'est pas une distance valable.
    private func meters(_ text: String) -> Double? {
        let clean = text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace }
        guard let value = Double(clean), value.isFinite, value >= 0, value < 1_000_000 else { return nil }
        return value * GearText.factor(units)
    }

    private func save() {
        guard let start = meters(initial.isEmpty ? "0" : initial) else { problem = tr("Vérifie le kilométrage initial."); return }
        // `meters` lit le nombre dans l'unité affichée ; hors distance, on revient au nombre saisi.
        let entered = limit.isEmpty ? nil : meters(limit).map { limitUnit == .distance ? $0 : $0 / GearText.factor(units) }
        let isWhole = limitUnit != .months && limitUnit != .sessions || entered.map { abs($0 - $0.rounded()) < 0.000_001 } ?? true
        guard limit.isEmpty || ((entered ?? 0) > 0 && isWhole && (limitUnit != .months || (entered ?? 0) <= 240)) else { problem = tr("Vérifie la limite."); return }
        gear.brand = trimmed(gear.brand)
        gear.model = trimmed(gear.model)
        gear.notes = trimmed(gear.notes)
        gear.initialMeters = start
        gear.limit = entered.map { .init(unit: limitUnit, value: limitUnit == .distance ? $0 : ($0 * 100).rounded() / 100) }
        gear.label = gear.label.map(trimmed).flatMap { $0.isEmpty ? nil : $0 }
        let value = gear, sports = gear.parent == nil ? self.sports : []
        focus = nil
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            // Avant l'enregistrement : une limite déjà dépassée est signalée aussitôt.
            let isAllowed = value.limit == nil || value.isArchived || LaunchArguments.hides_permissions ? true : await GearAlerts.shared.authorize()
            do {
                // Les photos déjà traitées sortent de la liste : réessayer ne les ajoute pas deux fois.
                while let photo = removed.first {
                    try await SessionPhotoStore.gear.remove(photo)
                    removed.removeFirst()
                }
                while let photo = added.first {
                    try await SessionPhotoStore.gear.add(photo.data, to: value.id)
                    added.removeFirst()
                }
                try await model.gear.update { $0.save(value, sports: sports) }
                if isAllowed { dismiss() } else { lacksNotifications = true }
            } catch {
                kept = await SessionPhotoStore.gear.photos(value.id).filter { !removed.contains($0) }
                problem = tr("Enregistrement impossible. \(error.localizedDescription)")
            }
        }
    }
}
