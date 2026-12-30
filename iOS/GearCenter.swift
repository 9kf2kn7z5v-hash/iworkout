import SwiftUI
import UserNotifications
import iWorkoutShared

/// Chaussures et vélos : kilométrage à jour et limites signalées.
@MainActor
@Observable
final class GearCenter {
    private(set) var locker = GearLocker()
    private(set) var usage: [UUID: GearLocker.Usage] = [:]
    /// Toutes les activités connues, les plus récentes d'abord.
    private(set) var activities: [RunningSession] = []
    private(set) var isLoaded = false
    private(set) var issue: String?
    @ObservationIgnored private var units = UnitSystem.metric
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isAlerting = false

    /// Nouvelle lecture de l'historique : séance reçue, importée ou supprimée.
    func use(_ activities: [RunningSession], units: UnitSystem) {
        self.units = units
        Task {
            let sorted = await Task.detached(priority: .utility) { activities.sorted { $0.startDate > $1.startDate } }.value
            if sorted != self.activities { self.activities = sorted }
            await reload()
        }
    }

    func reload() async {
        do {
            locker = try await GearStore.shared.load()
            isLoaded = true
            issue = nil
            await measure()
        } catch { issue = tr("L’équipement n’a pas pu être lu. Déverrouille l’iPhone puis réessaie.") }
    }

    func update(_ change: @escaping @Sendable (inout GearLocker) -> Void) async throws {
        locker = try await GearStore.shared.update(change)
        isLoaded = true
        await measure()
    }

    private func measure() async {
        generation += 1
        let request = generation, locker = self.locker, activities = self.activities
        let fresh = await Task.detached(priority: .userInitiated) { locker.usage(activities) }.value
        guard request == generation else { return }
        if fresh != usage { usage = fresh }
        await signal()
    }

    func used(_ gear: Gear) -> GearLocker.Usage { usage[gear.id] ?? .init(meters: gear.initialMeters) }

    /// Une notification par limite atteinte. Sans autorisation, elle reste due et partira une fois l'accès donné.
    private func signal() async {
        guard !isAlerting else { return }
        isAlerting = true
        defer { isAlerting = false }
        for gear in locker.due(usage) {
            guard let limit = gear.limit, await GearAlerts.shared.send(gear, text: GearText.reached(gear, used(gear), units), on: nil) else { continue }
            await mark(gear, limit)
        }
        // Une limite en mois est confiée à l'iPhone : elle sonne même si l'app n'est pas ouverte.
        await GearAlerts.shared.cancel(keeping: locker.datedReminders)
        for (gear, date) in locker.upcoming() {
            guard let limit = gear.limit, await GearAlerts.shared.send(gear, text: GearText.reached(gear, used(gear), units), on: date) else { continue }
            await mark(gear, limit)
        }
    }

    private func mark(_ gear: Gear, _ limit: Gear.Limit) async {
        if let marked = try? await GearStore.shared.update({ $0.mark_alerted(gear.id, limit: limit.value) }) { locker = marked }
    }

    /// Sports proposés : les plus courants, puis ceux de l'historique.
    func sports(_ kind: Gear.Kind) -> [String] {
        let known = Set(activities.map { Gear.sport($0.activityTypeName) })
        switch kind {
        case .accessory:
            let usual = ["Course à pied", "Marche", "Randonnée", "Cyclisme"]
            return usual + known.filter { !usual.contains($0) && $0 != "Activité" }.sorted()
        case .bike:
            return ["Cyclisme"] + known.filter { Gear.is_cycling($0) && $0 != "Cyclisme" }.sorted()
        case .shoes:
            let usual = ["Course à pied", "Marche", "Randonnée", "Renforcement musculaire"]
            return usual + known.filter { !usual.contains($0) && $0 != "Natation" && $0 != "Activité" }.sorted()
        }
    }
}

/// Notifications de limite atteinte, visibles aussi quand l'app est ouverte.
final class GearAlerts: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = GearAlerts()
    private static let prefix = "iworkout.gear."

    /// À appeler dès le lancement : c'est ainsi que l'app reçoit le toucher sur une notification.
    func listen() { UNUserNotificationCenter.current().delegate = self }

    /// Demande l'autorisation si besoin. Faux si les notifications ne peuvent pas s'afficher.
    func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        return await center.notificationSettings().alertSetting == .enabled
    }

    /// Tout de suite, ou à une date donnée. Le même équipement n'a jamais deux rappels en attente.
    func send(_ gear: Gear, text: String, on date: Date?) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return false }
        let content = UNMutableNotificationContent()
        content.title = tr("Limite atteinte : \(gear.name)")
        content.body = text
        content.sound = .default
        let trigger = date.map { UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0), repeats: false) }
        do {
            try await center.add(UNNotificationRequest(identifier: Self.prefix + gear.id.uuidString, content: content, trigger: trigger))
            return true
        } catch { return false }
    }

    /// Annule les rappels datés d'un équipement archivé, supprimé ou sans limite en mois.
    func cancel(keeping ids: Set<UUID>) async {
        let center = UNUserNotificationCenter.current(), kept = Set(ids.map { Self.prefix + $0.uuidString })
        let gone = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) && !kept.contains($0) }
        if !gone.isEmpty { center.removePendingNotificationRequests(withIdentifiers: gone) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Les autres notifications de l'app gardent leur comportement : rien à l'écran quand elle est ouverte.
        completionHandler(notification.request.identifier.hasPrefix(Self.prefix) ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier.hasPrefix(Self.prefix) {
            Task { @MainActor in WorkoutDestination.gear.open() }
        }
        completionHandler()
    }
}

enum GearText {
    static func factor(_ units: UnitSystem) -> Double { units == .imperial ? 1_609.344 : 1_000 }
    static func unit(_ units: UnitSystem) -> String { units == .imperial ? "mi" : "km" }
    /// Un kilométrage d'usure se lit sans décimale.
    static func distance(_ meters: Double, _ units: UnitSystem) -> String {
        (meters / factor(units)).formatted(.number.locale(.app).precision(.fractionLength(0))) + " " + unit(units)
    }
}

extension GearText {
    static func amount(_ value: Double, _ unit: Gear.Limit.Unit, _ units: UnitSystem) -> String {
        let whole = Int(value.rounded(.down))
        switch unit {
        case .distance: return distance(value, units)
        case .hours: return tr("\(whole) h")
        case .sessions: return tr("\(whole) séance\(whole > 1 ? "s" : "")")
        case .months: return tr("\(whole) mois")
        }
    }

    static func unit(_ unit: Gear.Limit.Unit, _ units: UnitSystem) -> String {
        switch unit {
        case .distance: self.unit(units)
        case .hours: tr("heures")
        case .sessions: tr("séances")
        case .months: tr("mois")
        }
    }

    static func reached(_ gear: Gear, _ usage: GearLocker.Usage, _ units: UnitSystem) -> String {
        guard let limit = gear.limit else { return "" }
        let fixed = amount(limit.value, limit.unit, units)
        return limit.unit == .months ? tr("Utilisation depuis \(fixed).") : tr("\(amount(gear.used(usage, unit: limit.unit), limit.unit, units)) d’utilisation, limite fixée à \(fixed).")
    }
}

/// Accessoire proposé, avec une limite indicative quand il en existe une d'usage.
struct GearSuggestion: Hashable {
    let name: String
    var limit: Gear.Limit?

    static func list(for parent: Gear.Kind?) -> [GearSuggestion] {
        func km(_ name: String, _ value: Double) -> GearSuggestion { .init(name: name, limit: .init(unit: .distance, value: value * 1_000)) }
        switch parent {
        case .bike:
            return [km(tr("Chaîne"), 4_000), km(tr("Pneu avant"), 5_000), km(tr("Pneu arrière"), 4_000), .init(name: tr("Plaquettes de frein")), .init(name: tr("Cassette")),
                    km(tr("Révision"), 2_000), .init(name: tr("Pédales")), .init(name: tr("Capteur de puissance"))]
        case .shoes: return [.init(name: tr("Semelles")), .init(name: tr("Lacets")), .init(name: tr("Capteur de foulée"))]
        default:
            return [tr("Ceinture cardio"), tr("Pile de la ceinture cardio"), tr("Semelles"), tr("Sac d’hydratation"), tr("Bâtons"), tr("Lampe frontale"), tr("Casque"), tr("Home trainer"), tr("Tapis de course"),
                    tr("Lunettes de natation"), tr("Combinaison")].map { .init(name: $0) }
        }
    }
}

extension Gear.Kind {
    private func pick(_ shoes: String, _ bike: String, _ accessory: String) -> String { self == .shoes ? shoes : self == .bike ? bike : accessory }
    var symbol: String { pick("shoe.2", "bicycle", "wrench.and.screwdriver") }
    var title: String { pick(tr("Chaussures"), tr("Vélo"), tr("Accessoires")) }
    var plural: String { pick(tr("Chaussures"), tr("Vélos"), tr("Accessoires")) }
    var none: String { pick(tr("Aucune paire"), tr("Aucun vélo"), tr("Aucun")) }
    var add: String { pick(tr("Ajouter une paire"), tr("Ajouter un vélo"), tr("Ajouter un accessoire")) }
    var new: String { pick(tr("Nouvelle paire"), tr("Nouveau vélo"), tr("Accessoire")) }
    var brands: [String] {
        self == .accessory ? [] : self == .bike ? ["BMC", "Btwin", "Cannondale", "Canyon", "Cube", "Giant", "Lapierre", "Look", "Orbea", "Origine", "Scott", "Specialized", "Trek", "Van Rysel"]
            : ["Adidas", "Altra", "Asics", "Brooks", "Hoka", "Kiprun", "La Sportiva", "Merrell", "Mizuno", "New Balance", "Nike", "On", "Puma", "Salomon", "Saucony"]
    }
}
