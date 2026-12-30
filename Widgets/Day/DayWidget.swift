import HealthKit
import SwiftUI
import WidgetKit
import iWorkoutShared

private struct DayEntry: TimelineEntry {
    let date: Date
    let board: DayBoard

    init(date: Date, board: DayBoard) {
        WidgetLanguage.refresh()
        self.date = date
        self.board = board
    }
}

private struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: Date(), board: DayBoard(read: Date())) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (DayEntry) -> Void) {
        Task { let now = Date(); completion(DayEntry(date: now, board: await DayReader().board(now: now))) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<DayEntry>) -> Void) {
        Task {
            let now = Date(), board = await DayReader().board(now: now)
            // L'énergie baisse avec l'heure entre deux lectures. À minuit, une nouvelle journée commence.
            let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400 + 7_200))
            let end = min(midnight, now.addingTimeInterval(2 * 3_600))
            let entries = stride(from: now, to: end, by: 1_200).map { DayEntry(date: $0, board: board) }
            // Santé verrouillée rend la lecture précédente, ou aucun pouls.
            let answered = board.read == now && board.heart != nil
            let hasNight = board.sleep.map { Calendar.current.isDate($0.end, inSameDayAs: now) } ?? false
            completion(Timeline(entries: entries, policy: .after(DayRefresh.next(after: now, isComplete: answered && hasNight))))
        }
    }
}

/// Lit les mesures du jour dans Santé et y joint l'analyse transmise par l'app.
struct DayReader: Sendable {
    private let store = HKHealthStore()

    func board(now: Date) async -> DayBoard {
        let calendar = Calendar.current, start = calendar.startOfDay(for: now), share = DayShareStore.share()
        var board = DayBoard(read: now)
        var fresh: [WellnessDay] = []
        if HKHealthStore.isHealthDataAvailable() {
            let recovery = HealthKitRecoveryReader(), recent = now.addingTimeInterval(-40 * 3_600)
            async let hrv = recovery.fetch_hrv_sdnn_samples(start: now.addingTimeInterval(-30 * 86_400), end: now)
            async let segments = recovery.fetch_sleep_segments(start: now.addingTimeInterval(-21 * 86_400), end: now)
            async let resting = recovery.fetch_resting_heart_rate_samples(start: recent, end: now)
            async let efforts = workouts(from: now.addingTimeInterval(-30 * 86_400), to: now)
            async let summary = summary(now: now, calendar: calendar)
            async let meters = total(.distanceWalkingRunning, .meter(), from: start, to: now)
            async let steps = total(.stepCount, .count(), from: start, to: now)
            async let heart = latestHeart(from: now.addingTimeInterval(-86_400), to: now)
            let samples = await hrv, pulse = await heart
            // iPhone verrouillé : Santé ne répond pas, la dernière lecture du jour reste affichée.
            if pulse == nil, samples.isEmpty, let known = DayShareStore.board(), calendar.isDate(known.read, inSameDayAs: now) { return known }
            board.meters = await meters
            board.steps = await steps
            board.heart = pulse
            board.stress = StressEstimate(hrv: samples, efforts: await efforts, now: now)
            if let summary = await summary {
                let time = summary.activityMoveMode == .appleMoveTime
                board.moveIsTime = time
                board.move = time ? ring(summary.appleMoveTime, summary.appleMoveTimeGoal, .minute()) : ring(summary.activeEnergyBurned, summary.activeEnergyBurnedGoal, .kilocalorie())
                board.exercise = ring(summary.appleExerciseTime, summary.exerciseTimeGoal ?? summary.appleExerciseTimeGoal, .minute())
                board.stand = ring(summary.appleStandHours, summary.standHoursGoal ?? summary.appleStandHoursGoal, .count())
            } else { board.needsRings = true }
            let nights = await segments
            board.sleep = SleepNight(nights, hrv: samples, now: now)
            fresh = WellnessBuilder.days(segments: nights.filter { $0.end > recent }, hrv: samples.filter { $0.timestamp > recent }, resting: await resting, respiratory: [], wrist: [])
        }
        if let share {
            board.imperial = share.imperial
            board.energy = share.energy(fresh: fresh, now: now)
        }
        if board.heart != nil { DayShareStore.save(board) }
        return board
    }

    private func ring(_ value: HKQuantity, _ goal: HKQuantity, _ unit: HKUnit) -> DayBoard.Ring? {
        guard value.is(compatibleWith: unit), goal.is(compatibleWith: unit) else { return nil }
        return DayBoard.Ring(value: value.doubleValue(for: unit), goal: goal.doubleValue(for: unit))
    }

    private func summary(now: Date, calendar: Calendar) async -> HKActivitySummary? {
        var day = calendar.dateComponents([.era, .year, .month, .day], from: now)
        day.calendar = calendar
        return try? await HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: day)).result(for: store).last
    }

    /// Total de Santé, sans compter deux fois l'iPhone et la montre.
    private func total(_ type: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        let predicate = HKSamplePredicate.quantitySample(type: HKQuantityType(type), predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        return try? await HKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum).result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func latestHeart(from start: Date, to end: Date) async -> MetricSample? {
        let predicate = HKSamplePredicate.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let query = HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await query.result(for: store).first else { return nil }
        return HealthKitUnits.heart_rate_bpm(sample.quantity).map { MetricSample(timestamp: sample.endDate, value: $0) }
    }

    private func workouts(from start: Date, to end: Date) async -> [DateInterval] {
        let query = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))], sortDescriptors: [])
        return ((try? await query.result(for: store)) ?? []).map { DateInterval(start: $0.startDate, end: max($0.startDate, $0.endDate)) }
    }
}

struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DayShareStore.widget, provider: DayProvider()) { entry in
            DayBoardView(board: entry.board, date: entry.date)
                .containerBackground(DayBoardView.background, for: .widget)
        }
        .configurationDisplayName(tr("Ma journée"))
        .description(tr("Anneaux, nuit, énergie, distance, pas, pouls. Le stress et le score de sommeil sont estimés par iWorkout."))
        .supportedFamilies([.systemLarge])
    }
}
