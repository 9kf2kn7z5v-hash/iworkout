import SwiftUI
import WidgetKit
import iWorkoutShared

/// Transmet l'analyse du jour au widget « Ma journée ».
enum DayWidgetFeed {
    /// Les widgets suivent la langue de l'app.
    static func use(language: String?) {
        guard !StorageLocation.isIsolated else { return }
        let transmitted = AppLanguage.transmitted(language)
        guard DayShareStore.language != transmitted else { return }
        DayShareStore.language = transmitted
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func publish(_ athlete: AthleteSnapshot, imperial: Bool) {
        guard !StorageLocation.isIsolated else { return }
        Task.detached(priority: .utility) {
            if DayShareStore.save(DayShare(athlete, imperial: imperial)) { WidgetCenter.shared.reloadTimelines(ofKind: DayShareStore.widget) }
        }
    }

    /// En quittant l'app : le widget reçoit la dernière analyse, même si l'historique n'est pas fini
    /// de lire, et reprend les mesures de Santé.
    @MainActor static func leave(_ model: PhoneAppModel) {
        if !StorageLocation.isIsolated, let athlete = model.digests.athlete {
            _ = DayShareStore.save(DayShare(athlete, imperial: model.settings.unitSystem == .imperial))
        }
        WidgetCenter.shared.reloadTimelines(ofKind: DayShareStore.widget)
    }
}

#if DEBUG
/// Le widget à sa taille réelle, avec les données simulées (`--demo-page widget`).
struct DayWidgetPreview: View {
    @Environment(PhoneAppModel.self) private var model
    private var small: Bool { LaunchArguments.value("--demo-index") == "1" }

    var body: some View {
        let now = Date()
        ZStack {
            LinearGradient(colors: [.indigo.opacity(0.6), .teal.opacity(0.6)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 20) {
                if let athlete = model.digests.athlete { card(DayBoard.demo(DayShare(athlete, imperial: false), now: now), now) }
                if small { card(DayBoard(read: now), now) }
            }
        }
    }

    private func card(_ board: DayBoard, _ now: Date) -> some View {
        DayBoardView(board: board, date: now).padding(16)
            .frame(width: small ? 321 : 364, height: small ? 324 : 382)
            .background(DayBoardView.background, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

extension DayBoard {
    /// Données simulées pour les vérifications, jamais compilées dans la version installée.
    static func demo(_ share: DayShare, now: Date) -> DayBoard {
        var board = DayBoard(read: now)
        board.move = Ring(value: 412, goal: 600)
        board.exercise = Ring(value: 41, goal: 30)
        board.stand = Ring(value: 7, goal: 12)
        board.meters = 8_430
        board.steps = 11_264
        board.heart = MetricSample(timestamp: now.addingTimeInterval(-240), value: 68)
        let past = (13..<200).map { MetricSample(timestamp: now.addingTimeInterval(-Double($0) * 3_600), value: 48 + 14 * sin(Double($0))) }
        let recent = zip([9.0, 7, 5, 3, 1], [55.0, 44, 38, 41, 36]).map { MetricSample(timestamp: now.addingTimeInterval(-$0 * 3_600), value: $1) }
        board.stress = StressEstimate(hrv: past + recent, now: now)
        board.energy = share.energy
        // Quinze nuits de cycles de 90 minutes.
        let cycle: [(String, Double)] = [("essentiel", 22), ("profond", 24), ("essentiel", 18), ("paradoxal", 20), ("éveillé", 3)]
        var segments: [SleepRecoveryMath.SleepSegment] = []
        for back in 0..<15 {
            var time = Calendar.current.startOfDay(for: now).addingTimeInterval(-Double(back) * 86_400 - 1_800)
            for turn in 0..<5 {
                for (stage, minutes) in cycle {
                    let length = 60 * (stage == "profond" ? minutes - Double(turn) * 5 : stage == "paradoxal" ? minutes + Double(turn) * 5 : minutes)
                    segments.append(.init(start: time, end: time.addingTimeInterval(length), stageName: stage, sourceName: "Démo"))
                    time += length
                }
            }
        }
        board.sleep = SleepNight(segments, now: now)
        return board
    }
}
#endif
