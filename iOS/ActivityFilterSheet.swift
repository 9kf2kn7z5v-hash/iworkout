import SwiftUI
import iWorkoutShared

/// Critères de recherche d'une séance. Le nombre de résultats suit chaque choix.
struct ActivityFilterSheet: View {
    @Environment(PhoneAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: ActivityFilter
    /// Activités à parcourir, avec ce que l'app sait d'elles.
    let facts: [ActivityFacts]

    private var matches: Int { facts.reduce(0) { $0 + (filter.matches($1) ? 1 : 0) } }

    /// Valeurs présentes dans l'historique, des plus fréquentes aux plus rares.
    private func ranked(_ values: [String], keeping chosen: Set<String>) -> [String] {
        var counts = values.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        for value in chosen where counts[value] == nil { counts[value] = 0 }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }

    /// Paires portées ou encore en service, les plus utilisées d'abord. Une paire archivée reste cherchable par ses séances.
    private var shoes: [Gear] {
        let worn = facts.compactMap(\.shoes).reduce(into: [UUID: Int]()) { $0[$1, default: 0] += 1 }
        return model.gear.locker.items
            .filter { $0.kind == .shoes && (!$0.isArchived || worn[$0.id] != nil || filter.shoes.contains($0.id)) }
            .sorted { (worn[$0.id] ?? 0, $1.name) > (worn[$1.id] ?? 0, $0.name) }
    }

    var body: some View {
        let shoes = self.shoes
        let cities = ranked(facts.flatMap(\.cities), keeping: filter.cities)
        NavigationStack {
            ThemedForm {
                Section(tr("Type d’exercice")) {
                    ChipGrid(options: ranked(facts.map(\.sport), keeping: filter.sports), selection: $filter.sports, title: { tr(stored: $0) },
                             symbol: { ActivityTypePresentation.icon(for: $0) }, identifier: "filter-sport")
                }
                if !shoes.isEmpty {
                    Section(tr("Chaussures")) {
                        ChipGrid(options: shoes.map(\.id), selection: $filter.shoes, title: { id in shoes.first { $0.id == id }?.name ?? "" },
                                 symbol: { _ in Gear.Kind.shoes.symbol }, identifier: "filter-shoes", minimum: 240)
                    }
                }
                Section(tr("Mesures")) {
                    BoundsRow(title: tr("Distance"), bounds: $filter.distance, options: distances, identifier: "filter-distance")
                    BoundsRow(title: tr("Durée"), bounds: $filter.duration, options: Self.durations, identifier: "filter-duration")
                    BoundsRow(title: tr("Allure"), bounds: $filter.pace, options: paces, identifier: "filter-pace")
                }
                Section {
                    BoundsRow(title: tr("Départ"), bounds: $filter.hours, options: Self.hours, identifier: "filter-hours")
                } footer: { Text(tr("De 22 h à 5 h passe par minuit.")) }
                Section {
                    ChipGrid(options: ActivityFilter.Sky.allCases, selection: $filter.skies, title: \.rawValue, symbol: \.symbol, identifier: "filter-sky")
                    BoundsRow(title: tr("Température"), bounds: $filter.temperature, options: Self.temperatures, identifier: "filter-temperature")
                    Toggle(isOn: $filter.highPollen) { Label(tr("Pollens élevés"), systemImage: "allergens") }
                } header: { Text(tr("Météo")) } footer: {
                    let unknown = facts.filter { $0.conditions?.weather == nil }.count
                    if unknown > 0 { Text(tr(grouped: "Météo inconnue pour \(unknown) activité\(unknown > 1 ? "s" : "") sur \(facts.count).")) }
                }
                if !cities.isEmpty {
                    Section(tr("Ville")) {
                        NavigationLink { CityChoice(cities: cities, selection: $filter.cities) } label: {
                            LabeledContent(tr("Ville"), value: filter.cities.isEmpty ? tr("Toutes") : filter.cities.sorted().joined(separator: ", "))
                        }
                        .accessibilityIdentifier("filter-city")
                    }
                }
                Section(tr("Mes ajouts")) {
                    Toggle(isOn: $filter.favorites) { Label(tr("Favoris"), systemImage: "star") }.accessibilityIdentifier("filter-favorites")
                    Toggle(isOn: $filter.photos) { Label(tr("Avec photo"), systemImage: "photo") }.accessibilityIdentifier("filter-photos")
                    Toggle(isOn: $filter.notes) { Label(tr("Avec notes"), systemImage: "text.alignleft") }.accessibilityIdentifier("filter-notes")
                }
            }
            .navigationTitle(tr("Filtrer")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(tr("Effacer")) { filter = ActivityFilter() }.disabled(!filter.isActive).accessibilityIdentifier("filter-clear")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { dismiss() } label: {
                    Text(matches == 0 ? tr("Aucune activité") : tr("Voir \(matches) activité\(matches > 1 ? "s" : "")"))
                        .font(.headline).monospacedDigit().frame(maxWidth: .infinity, minHeight: 34)
                }
                .iw_prominent().accessibilityIdentifier("filter-apply")
                .padding(.horizontal, IWTheme.marginH).padding(.vertical, 10).background(.bar)
            }
        }
    }

    // MARK: - Valeurs proposées

    typealias Option = BoundsRow.Option

    private var distances: [Option] {
        [1.0, 2, 3, 5, 8, 10, 12, 15, 20, 21, 25, 30, 42].map { Option(value: $0 * model.units.metersPerUnit, label: "\(Int($0)) \(model.units.lengthUnit)") }
    }

    /// Allures rondes dans l'unité choisie, comparées en secondes par kilomètre.
    private var paces: [Option] {
        let kilometers = model.units.metersPerUnit / 1_000
        return stride(from: 180.0, through: 900, by: 15).map { seconds in
            Option(value: seconds / kilometers, label: Formatters.pace_string(sec_per_km: seconds / kilometers, unitSystem: model.settings.unitSystem))
        }
    }

    private static var durations: [Option] {
        [10.0, 20, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300].map { Option(value: $0 * 60, label: Formatters.short_hours($0 / 60)) }
    }
    private static var hours: [Option] { (0...23).map { Option(value: Double($0), label: AppLanguage.hourText($0)) } }
    private static let temperatures = stride(from: -10.0, through: 40, by: 5).map { Option(value: $0, label: "\(Int($0)) °C") }
}

/// « De … à … », chaque borne pouvant rester ouverte.
struct BoundsRow: View {
    struct Option: Identifiable, Hashable {
        let value: Double
        let label: String
        var id: Double { value }
    }

    let title: String
    @Binding var bounds: Bounds
    let options: [Option]
    let identifier: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(title)
                Spacer(minLength: 4)
                pickers
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                HStack(spacing: 6) { pickers }
            }
        }
    }

    @ViewBuilder private var pickers: some View {
        picker("min.", tr("\(title) minimale"), $bounds.low, "\(identifier)-min")
        Text(tr("à")).font(.subheadline).foregroundStyle(IWTheme.textSecondary)
        picker("max.", tr("\(title) maximale"), $bounds.high, "\(identifier)-max")
    }

    private func picker(_ empty: String, _ name: String, _ value: Binding<Double?>, _ id: String) -> some View {
        Menu {
            Picker(name, selection: value) {
                Text(tr("Sans limite")).tag(Double?.none)
                ForEach(options) { Text($0.label).tag(Optional($0.value)) }
            }
        } label: {
            Text(options.first { $0.value == value.wrappedValue }?.label ?? empty)
                .font(.subheadline.weight(value.wrappedValue == nil ? .regular : .semibold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(value.wrappedValue == nil ? IWTheme.textSecondary : IWTheme.accent)
                .padding(.horizontal, 12).frame(minWidth: 66, minHeight: 34)
                .background(IWTheme.tile, in: Capsule())
                .contentShape(Capsule())
        }
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}

/// Choix multiples sous forme de pastilles.
struct ChipGrid<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Set<Value>
    let title: (Value) -> String
    let symbol: (Value) -> String
    let identifier: String
    /// Largeur d'une pastille : les noms longs prennent toute la ligne.
    var minimum: CGFloat = 128
    /// Même place pour tous les symboles : les noms commencent au même endroit.
    @ScaledMetric(relativeTo: .subheadline) private var symbolSide: CGFloat = 20

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(options, id: \.self) { option in
                let active = selection.contains(option)
                Button { selection.formSymmetricDifference([option]) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: symbol(option)).resizable().scaledToFit().frame(width: symbolSide, height: symbolSide).accessibilityHidden(true)
                        Text(title(option)).font(.subheadline.weight(active ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                        .foregroundStyle(active ? IWTheme.onAccent : IWTheme.textPrimary)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 38)
                        .background(active ? IWTheme.accent : IWTheme.tile, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("\(identifier)-\(title(option))")
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CityChoice: View {
    let cities: [String]
    @Binding var selection: Set<String>
    @State private var query = ""

    var body: some View {
        ThemedList {
            ForEach(cities.filter { query.isEmpty || $0.localizedStandardContains(query) }, id: \.self) { city in
                Button { selection.formSymmetricDifference([city]) } label: {
                    HStack {
                        Text(city).foregroundStyle(IWTheme.textPrimary)
                        Spacer()
                        if selection.contains(city) { Image(systemName: "checkmark").foregroundStyle(IWTheme.accent) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection.contains(city) ? .isSelected : [])
            }
        }
        .searchable(text: $query, prompt: tr("Ville"))
        .navigationTitle(tr("Ville")).navigationBarTitleDisplayMode(.inline)
    }
}

/// Météo et pollens d'une activité, en pastilles lisibles sur une carte comme sur un fond uni.
struct ConditionBadges: View {
    let conditions: SessionConditions
    /// Posés sur une carte, ils portent leur propre fond sombre ; ailleurs, le texte suffit.
    var overMap = true

    var body: some View {
        HStack(spacing: 6) {
            if let weather = conditions.weather {
                let degrees = Formatters.number_string(weather.temperatureCelsius, decimals: 0)
                badge {
                    WeatherGlyph(symbol: weather.displaySymbol)
                    Text("\(degrees) °C").monospacedDigit()
                }
                .accessibilityLabel(tr(grouped: "Météo : \(weather.condition?.label ?? "") \(degrees) degrés"))
            }
            if let pollen = conditions.air?.worstPollen, pollen.level != .none {
                badge {
                    Image(systemName: "allergens").foregroundStyle(pollen.level.color)
                    Text(tr(grouped: "Pollen \(pollen.level.label.lowercased())"))
                }
                .accessibilityLabel(tr(grouped: "Pollen \(pollen.level.label.lowercased()), \(pollen.species.label.lowercased())"))
            }
        }
        .transformEnvironment(\.colorScheme) { if overMap { $0 = .dark } }
    }

    private func badge(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 5) { content() }
            .font(.caption.weight(.medium)).foregroundStyle(overMap ? .white : IWTheme.textSecondary).lineLimit(1)
            .padding(.horizontal, overMap ? 8 : 0).padding(.vertical, overMap ? 4 : 0)
            .background(.black.opacity(overMap ? 0.55 : 0), in: Capsule())
            .accessibilityElement(children: .ignore)
    }
}
