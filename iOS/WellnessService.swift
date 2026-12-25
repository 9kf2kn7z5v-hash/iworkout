import Foundation
import HealthKit
import iWorkoutShared

/// Nuits et mesures de repos des quatre derniers mois. La dernière lecture est conservée
/// sur l'appareil pour un affichage immédiat, puis relue dans Santé en arrière-plan.
actor WellnessService {
    static let span = 120.0
    private let reader = HealthKitRecoveryReader()
    private var url: URL { StorageLocation.caches.appendingPathComponent("Recuperation.json") }

    func stored() -> [WellnessDay] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WellnessDay].self, from: data)) ?? []
    }

    /// Nil si Santé est indisponible : la dernière lecture reste alors affichée.
    func read(now: Date = Date()) async -> [WellnessDay]? {
        #if DEBUG
        if await MainActor.run(body: { LaunchArguments.is_demo_mode }) { return DemoWellness.days(now: now) }
        #endif
        guard HealthKitAuthorization.is_available() else { return nil }
        let start = now.addingTimeInterval(-Self.span * 86_400)
        async let segments = reader.fetch_sleep_segments(start: start, end: now)
        async let hrv = reader.fetch_hrv_sdnn_samples(start: start, end: now)
        async let resting = reader.fetch_resting_heart_rate_samples(start: start, end: now)
        async let respiratory = reader.fetch_respiratory_rate_samples(start: start, end: now)
        async let wrist = reader.fetch_wrist_temperature_samples(start: start, end: now)
        let days = WellnessBuilder.days(segments: await segments, hrv: await hrv, resting: await resting, respiratory: await respiratory, wrist: await wrist)
        // Santé verrouillée renvoie des listes vides : ne pas effacer la dernière lecture.
        guard !days.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Relu à chaque ouverture, écrit seulement si une mesure a changé.
        if let data = try? encoder.encode(days), data != (try? Data(contentsOf: url)) {
            try? FileManager.default.createDirectory(at: StorageLocation.caches, withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        return days
    }
}
