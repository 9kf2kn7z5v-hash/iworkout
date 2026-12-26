import Foundation

/// Paire de chaussures, vélo ou accessoire dont on suit l'usure.
public struct Gear: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { 
        case shoes, bike
        /// Pièce d'un vélo, semelles, ceinture cardio… Rattaché à un équipement ou utilisé seul.
        case accessory
        /// Un seul équipement de ces types par séance ; les accessoires, eux, se cumulent.
        public static let main: [Kind] = [.shoes, .bike]
    }

    public struct Limit: Codable, Hashable, Sendable {
        public enum Unit: String, Codable, CaseIterable, Sendable { case distance, hours, sessions, months }
        public let unit: Unit
        /// Mètres, heures, séances ou mois.
        public let value: Double
        public init(unit: Unit, value: Double) {
            self.unit = unit
            self.value = value
        }
    }

    /// Usage relevé au moment d'un remplacement ou d'un entretien.
    public struct Replacement: Codable, Hashable, Sendable {
        public let date: Date
        public let from: Date?
        public let meters: Double
        public let seconds: Double
        public let count: Int
    }


    /// Période pendant laquelle l'équipement est utilisé par défaut pour un sport.
    /// Changer de paire par défaut ferme la période : les kilomètres passés restent acquis.
    public struct Rule: Codable, Hashable, Sendable {
        public let sport: String
        public var from: Date
        public var until: Date?
        public init(sport: String, from: Date, until: Date? = nil) {
            self.sport = sport
            self.from = from
            self.until = until
        }
        func covers(_ date: Date) -> Bool { date >= from && until.map { date < $0 } ?? true }
    }

    public let id: UUID
    public let kind: Kind
    public var brand: String
    public var model: String
    public var startDate: Date?
    public var initialMeters: Double
    public var limitMeters: Double?
    public var notes: String
    public internal(set) var rules: [Rule] = []
    public internal(set) var archivedAt: Date?
    /// Nom de l'accessoire (« Chaîne ») ; la marque et le modèle restent facultatifs.
    public var label: String?
    /// Vélo ou paire dont l'accessoire partage les séances.
    public var parent: UUID?
    /// Limite en heures, en séances ou en mois. En distance, elle reste dans `limitMeters`.
    private var otherLimit: Limit?
    private var history: [Replacement]?
    /// Dernière remise à zéro : ce qui précède ne compte plus.
    public internal(set) var countedFrom: Date?
    /// Limite pour laquelle la notification a déjà été envoyée.
    public internal(set) var alertedLimit: Double?

    public init(id: UUID = UUID(), kind: Kind, brand: String = "", model: String = "", startDate: Date? = nil,
                initialMeters: Double = 0, limitMeters: Double? = nil, notes: String = "") {
        self.id = id
        self.kind = kind
        self.brand = brand
        self.model = model
        self.startDate = startDate
        self.initialMeters = initialMeters
        self.limitMeters = limitMeters
        self.notes = notes
    }

    public var product: String { [brand, model].filter { !$0.isEmpty }.joined(separator: " ") }
    public var name: String { label.flatMap { $0.isEmpty ? nil : $0 } ?? product }
    public var limit: Limit? {
        get { otherLimit ?? limitMeters.flatMap { $0 > 0 ? Limit(unit: .distance, value: $0) : nil } }
        set {
            limitMeters = newValue?.unit == .distance ? newValue?.value : nil
            otherLimit = newValue?.unit == .distance ? nil : newValue
        }
    }
    public internal(set) var replacements: [Replacement] {
        get { history ?? [] }
        set { history = newValue.isEmpty ? nil : newValue }
    }
    /// Échéance d'une limite en mois, à 10 h pour ne réveiller personne.
    public func due_date(_ calendar: Calendar = .current) -> Date? {
        guard let limit, limit.unit == .months, let startDate,
              let day = calendar.date(byAdding: .month, value: Int(limit.value), to: calendar.startOfDay(for: startDate)) else { return nil }
        return calendar.date(byAdding: .hour, value: 10, to: day)
    }

    /// Usage dans l'unité de la limite.
    public func used(_ usage: GearLocker.Usage, unit: Limit.Unit, now: Date = Date()) -> Double {
        switch unit {
        case .distance: usage.meters
        case .hours: usage.seconds / 3_600
        case .sessions: Double(usage.count)
        case .months:
            // Part de l'échéance écoulée, ramenée en mois : les mois n'ont pas tous la même longueur.
            startDate.flatMap { start in due_date().map { max(0, now.timeIntervalSince(start) / max(1, $0.timeIntervalSince(start))) * (limit?.value ?? 0) } } ?? 0
        }
    }

    /// Usure par rapport à la limite, dans l'unité de celle-ci. Nil sans limite.
    public struct Wear: Equatable, Sendable {
        public let limit: Limit
        public let used: Double
        /// 1 à la limite, davantage au-delà.
        public let share: Double
        public let left: Double
        /// Usage moyen d'une séance, pour une limite en distance ou en heures.
        public let perSession: Double?
        /// Séances possibles avant la limite, à cette moyenne.
        public let sessionsLeft: Int?
        /// Date où la limite serait atteinte au rythme tenu depuis le début d'utilisation.
        public let expected: Date?
    }

    public func wear(_ usage: GearLocker.Usage, now: Date = Date()) -> Wear? {
        guard let limit, limit.value > 0 else { return nil }
        let used = max(0, self.used(usage, unit: limit.unit, now: now)), left = max(0, limit.value - used)
        // Le kilométrage de départ ne vient pas des séances : il fausserait la moyenne et le rythme.
        let gained = limit.unit == .distance ? used - initialMeters : used
        let average = usage.count > 0 && gained > 0 && (limit.unit == .distance || limit.unit == .hours) ? gained / Double(usage.count) : nil
        var expected = left > 0 ? due_date() : nil
        if limit.unit != .months, left > 0, gained > 0, usage.count >= 3, let startDate {
            let elapsed = now.timeIntervalSince(startDate), wait = left / gained * elapsed
            // Moins de deux semaines de recul, ou une échéance à plus de cinq ans : rien de sérieux à annoncer.
            if elapsed >= 14 * 86_400, wait < 5 * 365 * 86_400 { expected = now.addingTimeInterval(wait) }
        }
        return Wear(limit: limit, used: used, share: used / limit.value, left: left, perSession: average,
                    sessionsLeft: average.map { Int((left / $0).rounded(.down)) }, expected: expected)
    }

    fileprivate func counts(_ date: Date) -> Bool {
        if let countedFrom, date < countedFrom { return false }
        return parent == nil || startDate.map { date >= $0 } ?? true
    }
    public var isArchived: Bool { archivedAt != nil }
    /// Sports pour lesquels cet équipement est actuellement utilisé par défaut.
    public var defaultSports: Set<String> { Set(rules.filter { $0.until == nil }.map(\.sport)) }

    /// Même regroupement que les volumes : dehors, tapis et imports sont un seul sport.
    public static func sport(_ activity: String) -> String { SportVolume.family(activity) }
    public static func is_cycling(_ sport: String) -> Bool {
        let value = sport.lowercased()
        return value.contains("cycl") || value.contains("vélo")
    }
}

/// Tout l'équipement et ses affectations. Un choix fait sur une séance l'emporte sur l'équipement par défaut.
public struct GearLocker: Codable, Equatable, Sendable {
    /// `gear` nil : aucune paire (ou aucun vélo) pour cette séance, même s'il y en a une par défaut.
    public struct Choice: Codable, Equatable, Sendable {
        public let kind: Gear.Kind
        public let gear: UUID?
        /// Accessoire retiré d'une séance où il serait compté par défaut.
        public var excluded: Bool?
    }

    public struct Usage: Equatable, Sendable {
        public var meters = 0.0
        public var seconds = 0.0
        public var count = 0
        public var lastDate: Date?
        public init(meters: Double = 0) { self.meters = meters }
    }

    public private(set) var items: [Gear] = []
    /// Clé du journal (`SessionJournal.key`) : elle suit la séance entre Santé, l'import et la montre.
    public private(set) var choices: [UUID: [Choice]] = [:]
    public init() {}

    /// Reprend les chaussures saisies auparavant dans le journal.
    public init(journal: SessionJournal) {
        items = journal.equipment.map {
            var gear = Gear(id: $0.id, kind: .shoes, model: $0.name, initialMeters: $0.initialMeters, limitMeters: $0.reminderMeters)
            if $0.retired { gear.archivedAt = .distantPast }
            return gear
        }
        let known = Set(items.map(\.id))
        for (key, entry) in journal.entries {
            if let id = entry.equipment, known.contains(id) { choices[key] = [Choice(kind: .shoes, gear: id)] }
        }
    }

    public func item(_ id: UUID) -> Gear? { items.first { $0.id == id } }

    // MARK: - Affectation

    public func choice(_ kind: Gear.Kind, key: UUID) -> Choice? { choices[key]?.first { $0.kind == kind } }

    /// Équipement par défaut à cette date ; le plus récemment désigné l'emporte.
    public func default_gear(_ kind: Gear.Kind, sport: String, on date: Date) -> Gear? {
        var best: (gear: Gear, from: Date)?
        for item in items where item.kind == kind {
            for rule in item.rules where rule.sport == sport && rule.covers(date) && rule.from >= best?.from ?? .distantPast {
                best = (item, rule.from)
            }
        }
        return best?.gear
    }

    public func gear(_ kind: Gear.Kind, for session: RunningSession) -> Gear? {
        gear(kind, key: SessionJournal.key(session), activity: session.activityTypeName, on: session.startDate)
    }

    /// Même règle pour une ligne d'historique, dont la séance complète n'est pas chargée.
    public func gear(_ kind: Gear.Kind, key: UUID?, activity: String, on date: Date) -> Gear? {
        if let key, let choice = choice(kind, key: key) { return choice.gear.flatMap(item) }
        return default_gear(kind, sport: Gear.sport(activity), on: date)
    }

    /// Accessoire sans rattachement : le choix fait sur la séance, sinon ses sports par défaut.
    public func uses(_ accessory: Gear, in session: RunningSession) -> Bool {
        if let choice = choices[SessionJournal.key(session)]?.first(where: { $0.gear == accessory.id }) { return choice.excluded != true }
        let sport = Gear.sport(session.activityTypeName)
        return accessory.rules.contains { $0.sport == sport && $0.covers(session.startDate) }
    }

    public mutating func set_accessory(_ id: UUID, used: Bool, in keys: some Sequence<UUID>) {
        for key in keys {
            choices[key, default: []].removeAll { $0.gear == id }
            choices[key, default: []].append(Choice(kind: .accessory, gear: id, excluded: used ? nil : true))
        }
    }

    /// Accessoires rattachés à ce vélo ou à cette paire.
    public func attached(to id: UUID) -> [Gear] { items.filter { $0.parent == id } }

    /// L'équipement sert à cette séance, directement ou par ce à quoi il est rattaché.
    public func includes(_ gear: Gear, in session: RunningSession) -> Bool {
        guard gear.kind == .accessory else { return self.gear(gear.kind, for: session)?.id == gear.id }
        guard let parent = gear.parent else { return uses(gear, in: session) }
        return item(parent).map { includes($0, in: session) } ?? false
    }

    /// Affecte l'équipement à des séances ; `gear` nil les laisse sans équipement de ce type.
    public mutating func assign(_ gear: UUID?, kind: Gear.Kind, to keys: some Sequence<UUID>) {
        for key in keys {
            use_default(kind, for: key)
            choices[key, default: []].append(Choice(kind: kind, gear: gear))
        }
    }

    public mutating func use_default(_ kind: Gear.Kind, for key: UUID) {
        let others = (choices[key] ?? []).filter { $0.kind != kind }
        choices[key] = others.isEmpty ? nil : others
    }

    // MARK: - Usure

    /// Kilométrage de départ compris. Les copies retouchées et les doublons ne comptent pas.
    public func usage(_ sessions: [RunningSession]) -> [UUID: Usage] {
        var result = Dictionary(items.map { ($0.id, Usage(meters: $0.initialMeters)) }, uniquingKeysWith: { first, _ in first })
        guard !items.isEmpty else { return result }
        let accessories = items.filter { $0.kind == .accessory }
        var seen = Set<UUID>()
        for session in sessions where session.dataSource != "iworkout-edit" {
            guard seen.insert(SessionJournal.key(session)).inserted else { continue }
            var used = Gear.Kind.main.compactMap { gear($0, for: session)?.id }
            used += accessories.filter { item in item.parent.map(used.contains) ?? uses(item, in: session) }.map(\.id)
            for id in used where item(id)?.counts(session.startDate) == true {
                var usage = result[id] ?? Usage()
                if session.distanceMeters.isFinite, session.distanceMeters > 0 { usage.meters += session.distanceMeters }
                if session.activeDuration.isFinite, session.activeDuration > 0 { usage.seconds += session.activeDuration }
                usage.count += 1
                usage.lastDate = max(usage.lastDate ?? .distantPast, session.startDate)
                result[id] = usage
            }
        }
        return result
    }

    /// Un accessoire suit le sort de ce qui le porte.
    public func is_active(_ gear: Gear) -> Bool { !gear.isArchived && gear.parent.flatMap(item)?.isArchived != true }

    /// Équipements dont la limite est atteinte et pas encore signalée.
    public func due(_ usage: [UUID: Usage], now: Date = Date()) -> [Gear] {
        items.filter { gear in
            guard is_active(gear), let limit = gear.limit, limit.value > 0, gear.alertedLimit != limit.value else { return false }
            if limit.unit == .months { return gear.due_date().map { $0 <= now } ?? false }
            return gear.used(usage[gear.id] ?? Usage(meters: gear.initialMeters), unit: limit.unit) >= limit.value
        }
    }

    /// Échéances en mois encore à venir et pas encore confiées à l'iPhone.
    public func upcoming(now: Date = Date()) -> [(gear: Gear, date: Date)] {
        items.compactMap { gear in
            guard is_active(gear), let limit = gear.limit, gear.alertedLimit != limit.value, let date = gear.due_date(), date > now else { return nil }
            return (gear, date)
        }
    }

    /// Équipements dont un rappel daté peut rester programmé.
    public var datedReminders: Set<UUID> { Set(items.filter { is_active($0) && $0.due_date() != nil }.map(\.id)) }

    public mutating func mark_alerted(_ id: UUID, limit: Double) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].alertedLimit = limit
    }

    // MARK: - Gestion

    /// Ajoute ou modifie un équipement, avec les sports pour lesquels il sert par défaut.
    public mutating func save(_ gear: Gear, sports: Set<String>, now: Date = Date(), calendar: Calendar = .current) {
        var gear = gear
        let known = item(gear.id)
        // L'heure d'une remise à zéro est gardée : les séances du matin ne sont pas recomptées.
        if let date = gear.startDate, known?.startDate.map({ calendar.isDate($0, inSameDayAs: date) }) == true { gear.startDate = known?.startDate }
        else { gear.startDate = gear.startDate.map { calendar.startOfDay(for: $0) } }
        gear.replacements = known?.replacements ?? []
        gear.countedFrom = known?.countedFrom
        gear.rules = known?.rules ?? []
        gear.archivedAt = known?.archivedAt
        gear.alertedLimit = known?.alertedLimit
        if let known {
            // Nouvelle limite, ou kilométrage de départ revu à la baisse : la notification peut repartir.
            if known.limit != gear.limit || gear.initialMeters < known.initialMeters { gear.alertedLimit = nil }
            if known.startDate != gear.startDate {
                if gear.limit?.unit == .months { gear.alertedLimit = nil }
                if known.countedFrom != nil { gear.countedFrom = gear.startDate }
            }
            if let old = known.startDate, let new = gear.startDate, old != new {
                for index in gear.rules.indices where gear.rules[index].from == old { gear.rules[index].from = new }
            }
        }
        for index in gear.rules.indices where gear.rules[index].until == nil && !sports.contains(gear.rules[index].sport) {
            gear.rules[index].until = now
        }
        gear.rules.removeAll { rule in rule.until.map { $0 <= rule.from } ?? false }
        if let index = items.firstIndex(where: { $0.id == gear.id }) { items[index] = gear } else { items.append(gear) }
        guard !gear.isArchived, gear.parent == nil else { return }
        for sport in sports.subtracting(gear.defaultSports) {
            let start = gear.startDate ?? now
            let isLate = known != nil && (gear.rules.contains { $0.sport == sport } || holders(sport, besides: gear).contains { $0.from > start })
            open(sport, for: gear.id, from: isLate ? now : start)
        }
    }

    /// Un seul équipement par défaut à la fois : le précédent s'arrête là où le nouveau commence.
    private mutating func open(_ sport: String, for id: UUID, from: Date) {
        guard let own = items.firstIndex(where: { $0.id == id }) else { return }
        var rule = Gear.Rule(sport: sport, from: from)
        // Les accessoires se cumulent : aucun ne prend la place d'un autre.
        for index in items.indices where index != own && items[index].kind == items[own].kind && items[own].kind != .accessory {
            for position in items[index].rules.indices where items[index].rules[position].sport == sport && items[index].rules[position].until == nil {
                let other = items[index].rules[position].from
                if other > from { rule.until = min(rule.until ?? other, other) } else { items[index].rules[position].until = from }
            }
            items[index].rules.removeAll { rule in rule.until.map { $0 <= rule.from } ?? false }
        }
        items[own].rules.append(rule)
    }

    private func holders(_ sport: String, besides gear: Gear) -> [Gear.Rule] {
        guard gear.kind != .accessory else { return [] }
        return items.filter { $0.id != gear.id && $0.kind == gear.kind }.flatMap(\.rules).filter { $0.sport == sport && $0.until == nil }
    }

    /// Équipement actuellement utilisé par défaut pour ce sport, hors celui en cours de modification.
    public func holder(_ kind: Gear.Kind, sport: String, besides id: UUID) -> Gear? {
        guard kind != .accessory else { return nil }
        return items.first { $0.id != id && $0.kind == kind && $0.defaultSports.contains(sport) }
    }

    /// Une paire archivée garde ses séances et son kilométrage, mais n'est plus proposée ni utilisée par défaut.
    public mutating func archive(_ id: UUID, now: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id }), !items[index].isArchived else { return }
        for position in items[index].rules.indices where items[index].rules[position].until == nil { items[index].rules[position].until = now }
        items[index].rules.removeAll { rule in rule.until.map { $0 <= rule.from } ?? false }
        items[index].archivedAt = now
        forget_dates(id)
    }

    /// Un rappel daté est annulé à l'archivage : il faudra le programmer de nouveau.
    private mutating func forget_dates(_ id: UUID) {
        for index in items.indices where (items[index].id == id || items[index].parent == id) && items[index].limit?.unit == .months { items[index].alertedLimit = nil }
    }

    /// Pièce remplacée ou entretien fait : l'usage est noté dans l'historique et repart de zéro.
    public mutating func replace(_ id: UUID, usage: Usage, now: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].replacements.append(.init(date: now, from: items[index].startDate, meters: usage.meters, seconds: usage.seconds, count: usage.count))
        items[index].startDate = now
        items[index].countedFrom = now
        items[index].initialMeters = 0
        items[index].alertedLimit = nil
    }

    /// Redevient utilisable à partir de maintenant, sans reprendre la place d'une autre paire par défaut.
    public mutating func restore(_ id: UUID, now: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id }), let date = items[index].archivedAt else { return }
        let sports = Set(items[index].rules.filter { $0.until == date }.map(\.sport))
        items[index].archivedAt = nil
        let gear = items[index]
        for sport in sports where holders(sport, besides: gear).isEmpty { open(sport, for: id, from: now) }
    }

    /// Efface l'équipement et ses accessoires ; les séances restent, sans cette affectation.
    public mutating func remove(_ id: UUID) {
        let gone = Set(attached(to: id).map(\.id) + [id])
        items.removeAll { gone.contains($0.id) }
        for (key, list) in choices where list.contains(where: { $0.gear.map(gone.contains) == true }) {
            let others = list.filter { $0.gear.map(gone.contains) != true }
            choices[key] = others.isEmpty ? nil : others
        }
    }
}
