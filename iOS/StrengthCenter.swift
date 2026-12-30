import SwiftUI
import iWorkoutShared

/// Séances de musculation : muscles et séries de la montre, corrections de l'iPhone et historique.
@MainActor
@Observable
final class StrengthCenter {
    /// Séances de musculation connues, les plus récentes d'abord.
    private(set) var sessions: [RunningSession] = []
    private(set) var history = StrengthHistory()
    private(set) var issue: String?
    private var overrides: [UUID: StrengthLog] = [:]

    func use(_ activities: [RunningSession]) {
        let known = activities.filter(\.isStrength).sorted { $0.startDate > $1.startDate }
        if known != sessions { sessions = known }
        rebuild()
        warm_mannequin()
        Task {
            do { overrides = try await StrengthStore.shared.load(); issue = nil } catch { issue = tr("Tes corrections de musculation n’ont pas pu être lues. Déverrouille l’iPhone puis réessaie.") }
            rebuild()
        }
    }

    /// La correction de l'iPhone l'emporte sur ce qu'a noté la montre.
    func log(_ session: RunningSession) -> StrengthLog? {
        let log = overrides[SessionJournal.key(session)] ?? session.strength
        return log?.isEmpty == false ? log : nil
    }

    func is_corrected(_ session: RunningSession) -> Bool { overrides[SessionJournal.key(session)] != nil }

    /// `nil` revient à ce qu'a noté la montre.
    func save(_ log: StrengthLog?, for session: RunningSession) async throws {
        overrides = try await StrengthStore.shared.set(log, for: SessionJournal.key(session))
        rebuild()
    }

    /// Peint d'avance le mannequin des dernières séances : la page s'ouvre sans attendre.
    private func warm_mannequin() {
        guard !isWarm, !history.items.isEmpty else { return }
        isWarm = true
        let kind = Mannequin(rawValue: UserDefaults.standard.string(forKey: Mannequin.key) ?? "") ?? .male
        let muscles = Array(Set(history.items.suffix(6).flatMap { $0.log.muscles }))
        Task.detached(priority: .utility) { MannequinArt.prepare(kind, muscles: muscles) }
    }
    @ObservationIgnored private var isWarm = false

    private func rebuild() {
        let fresh = StrengthHistory(sessions.compactMap { session in
            log(session).map { .init(id: SessionJournal.key(session), date: session.startDate, log: $0) }
        })
        if fresh != history { history = fresh }
    }
}

extension Muscle {
    var color: Color { IWTheme.dynamic(light: tint.light, dark: tint.dark) }
}

enum StrengthText {
    /// Durée courte : 1:35.
    static func clock(_ seconds: Double) -> String { let value = Int(seconds.rounded()); return "\(value / 60):" + String(format: "%02d", value % 60) }
    static func number(_ value: Double) -> String { Formatters.number_string(value, decimals: value.rounded() == value ? 0 : 1) }
    static func kilos(_ value: Double) -> String { number(value) + " kg" }
    static func volume(_ value: Double) -> String { Formatters.number_string(value, decimals: 0) + " kg" }
    static func sets(_ count: Int) -> String { tr("\(count) série\(count > 1 ? "s" : "")") }
    static func rest(_ seconds: Int) -> String { seconds == 0 ? tr("sans rappel de repos") : tr("repos ") + clock(Double(seconds)) }
    /// Repos d'un exercice, qui peut changer d'une série à l'autre.
    static func rest(_ exercise: StrengthExercise) -> String {
        let rests = Set(exercise.allRests.filter { $0 > 0 })
        guard let low = rests.min(), let high = rests.max() else { return rest(0) }
        if low < high { return tr("repos ") + clock(Double(low)) + tr(" à ") + clock(Double(high)) }
        return rest(low) + (exercise.allRests.contains(0) ? tr(" selon la série") : "")
    }
    static func reps(_ count: Int) -> String { tr("\(count) répétition\(count > 1 ? "s" : "")") }
    /// Écart signé, vide s'il est nul.
    static func change(_ value: Double, _ unit: String = "") -> String? {
        value == 0 ? nil : (value > 0 ? "+" : "−") + number(abs(value)) + unit
    }
}
