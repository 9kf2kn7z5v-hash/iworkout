import XCTest
@testable import iWorkoutShared

final class TrainingProgramTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    func testNestedRecoveryOnlyBetweenRepetitions() throws {
        let plan = try XCTUnwrap(TrainingProgram.templates.first)
        let forecast = try plan.forecast()
        XCTAssertEqual(forecast.steps.count, 33)
        XCTAssertEqual(forecast.steps.filter { $0.role == .activeRest && $0.value == 60 }.count, 12)
        XCTAssertEqual(forecast.steps.filter { $0.role == .activeRest && $0.value == 180 }.count, 2)
        XCTAssertEqual(forecast.steps.filter { $0.goal == .meters && $0.value == 400 }.count, 15)
        XCTAssertEqual(forecast.seconds, 5460, accuracy: 1e-6)
        // 3 780 s à l'allure de référence, et 300 s d'accélération de 5'35" à 4'32"5 au km.
        let ramp = 300 * (1000 / 335.0 + 1000 / 272.5) / 2
        XCTAssertEqual(forecast.meters, 6000 + 3780 / 360.0 * 1000 + ramp, accuracy: 1e-6)
        XCTAssertEqual(forecast.minutesByIntensity.reduce(0, +), 91, accuracy: 1e-6)
        XCTAssertEqual(forecast.unknown, 0)
    }

    func testRecurrenceRetainsLocalTimeAndFreezesProgram() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 23, hour: 9)))
        var program = try XCTUnwrap(TrainingProgram.templates.first)
        let events = TrainingEvent.series(program: program, zones: .defaults, first: first, everyDays: 7, count: 3, calendar: calendar)
        program.name = "Copie"
        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(Set(events.map(\.id)).count, 3)
        XCTAssertTrue(events.allSatisfy { calendar.component(.hour, from: $0.date) == 9 && $0.program.name != program.name })
        XCTAssertEqual(try JSONDecoder().decode([TrainingEvent].self, from: JSONEncoder().encode(events)), events)
        XCTAssertTrue(TrainingEvent.series(program: program, zones: .defaults, first: first, everyDays: 0, count: 2).isEmpty)
    }

    func testForecastMissingAndStationarySteps() throws {
        let forecast = try TrainingProgram(name: "Libre", blocks: [
            .init(.free, .open), .init(.rest, .time, 60), .init(.work, .calories, 120), .init(.work, .ascent, 30)
        ]).forecast()
        XCTAssertEqual(forecast.unknown, 3)
        XCTAssertEqual(forecast.meters, 0)
        XCTAssertEqual(forecast.seconds, 60)
        XCTAssertEqual(forecast.plannedLoad, 0)
    }

    func testRejectsUnboundedOrInvalidPlans() {
        let empty = TrainingProgram(name: "Vide", blocks: [])
        XCTAssertThrowsError(try empty.expanded())
        let repeatSet = TrainingBlock(.group, children: [.init(.free)], iterations: 50)
        let tooLong = TrainingProgram(name: "Long", blocks: [.init(.group, children: [repeatSet], iterations: 50)])
        XCTAssertThrowsError(try tooLong.expanded())
        let invalid = TrainingProgram(name: "Allure", blocks: [.init(.work, .time, 60, target: .pace, lower: 300, upper: 270)])
        XCTAssertThrowsError(try invalid.expanded())
        XCTAssertThrowsError(try TrainingProgram(name: "FC", blocks: [.init(.work, .time, 60, target: .heartZone, zone: 7)]).expanded())
        XCTAssertThrowsError(try TrainingProgram(name: "Repos", blocks: [.init(.rest, .meters, 50)]).expanded())
        XCTAssertThrowsError(try TrainingProgram(name: "NaN", blocks: [.init(.work, .time, .nan)]).expanded())
        XCTAssertNotEqual(repeatSet.duplicate().children.first?.id, repeatSet.children.first?.id)
    }

    func testActualReviewInterpolatesDistanceAndExcludesPause() throws {
        let plan = TrainingProgram(name: "Répétitions", blocks: [
            .init(.group, children: [.init(.work, .meters, 105, target: .pace, lower: 249, upper: 251)], iterations: 2),
            .init(.cooldown, .time, 47.5, target: .heartZone, zone: 2)
        ])
        var session = RunningSession(id: UUID(), startDate: epoch, endDate: epoch.addingTimeInterval(120), sourceDevice: "test")
        session.activeDuration = 100
        session.pauses = [.init(start: epoch.addingTimeInterval(10), end: epoch.addingTimeInterval(30))]
        session.distanceMeters = 400
        for second in stride(from: 0, through: 120, by: 5) {
            let time = epoch.addingTimeInterval(Double(second))
            let active = RunningMath.active_duration(start: epoch, end: time, pauses: session.pauses)
            session.distanceSamples.append(.init(timestamp: time, value: active * 4))
            session.heartRateSamples.append(.init(timestamp: time, value: 130))
        }
        let review = try TrainingReview.compute(plan, session: session, zones: .defaults)
        XCTAssertEqual(review.rows.count, 3)
        XCTAssertEqual(review.rows.first?.seconds, 26.25)
        XCTAssertEqual(review.repetitions?.mean, 250)
        XCTAssertEqual(review.repetitions?.variation, 0)
        XCTAssertEqual(review.matched, 3)
        XCTAssertNil(review.interruptedReason)
    }

    func testOpenBlocksWaitForManualBoundaryAndDoNotInventFitnessData() throws {
        let program = TrainingProgram(name: "Manuel", blocks: [
            .init(.free, .open), .init(.work, .time, 60, target: .powerZone, zone: 3, lower: 200, upper: 250)
        ])
        let session = RunningSession(id: UUID(), startDate: epoch, endDate: epoch.addingTimeInterval(120), sourceDevice: "test")
        XCTAssertTrue(try TrainingReview.compute(program, session: session, zones: .defaults).rows.isEmpty)
        let result = try TrainingReview.compute(program, session: session, zones: .defaults, manualDurations: [0: 60])
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.targetCount, 0)
        XCTAssertNil(result.rows.last?.targetMean)
        XCTAssertNil(result.rows.last?.meters)
    }

    func testReviewRefusesInterpolationAcrossLongGap() throws {
        let plan = TrainingProgram(name: "Test", blocks: [.init(.work, .meters, 50)])
        var session = RunningSession(id: UUID(), startDate: epoch, endDate: epoch.addingTimeInterval(120), sourceDevice: "test")
        session.distanceSamples = [.init(timestamp: epoch, value: 0), .init(timestamp: session.endDate, value: 400)]
        let result = try TrainingReview.compute(plan, session: session, zones: .defaults)
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertNotNil(result.interruptedReason)
    }

    func testPreparationUsesHistoryAndAvoidsCalendarConflicts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let goal = TrainingRaceGoal(name: "10 km", meters: 10_000, seconds: 3100, date: epoch.addingTimeInterval(28 * 86400))
        let noData = try XCTUnwrap(TrainingPreparation.propose(goal: goal, runs: [], otherEvents: [], zones: .defaults,
                                                               now: epoch, calendar: calendar))
        XCTAssertEqual(noData.events.count, 1)
        let runs: [RunningSession] = (1...14).map { day in
            let start = epoch.addingTimeInterval(Double(-day * 2 * 86400))
            var session = RunningSession(id: UUID(), startDate: start, endDate: start.addingTimeInterval(1800), sourceDevice: "test")
            session.activeDuration = 1800
            session.distanceMeters = 6000
            return session
        }
        let busy = TrainingEvent(date: goal.date.addingTimeInterval(-2 * 86400),
                                 program: try XCTUnwrap(TrainingProgram.templates.first), zones: .defaults)
        let result = try XCTUnwrap(TrainingPreparation.propose(goal: goal, runs: runs, otherEvents: [busy], zones: .defaults,
                                                               now: epoch, calendar: calendar))
        XCTAssertGreaterThan(result.events.count, 1)
        XCTAssertTrue(result.events.allSatisfy { $0.raceGoalID == goal.id && $0.date > epoch && abs($0.date.timeIntervalSince(busy.date)) >= 2 * 86400 })
        XCTAssertEqual(result.events.last?.date, goal.date)
        XCTAssertTrue(try result.events.dropLast().allSatisfy { try $0.program.forecast().seconds <= 1800 })
    }

    func testProgramsSavedBeforeActivityChoiceStayRuns() throws {
        let plan = try XCTUnwrap(TrainingProgram.templates.first)
        let data = try JSONEncoder().encode(plan)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"sport\""))
        XCTAssertEqual(try JSONDecoder().decode(TrainingProgram.self, from: data).activity, .run)
        for sport in WorkoutSport.allCases {
            var copy = plan
            copy.activity = sport
            XCTAssertEqual(try JSONDecoder().decode(TrainingProgram.self, from: JSONEncoder().encode(copy)).activity, sport)
        }
        XCTAssertTrue(plan.fits(.run) && plan.fits(.treadmill))
        XCTAssertFalse(plan.fits(.walk) || plan.fits(.strength))
    }

    func testStrengthRefusesDistanceThenAdapts() throws {
        var plan = try XCTUnwrap(TrainingProgram.templates.first)
        plan.setActivity(.strength)
        XCTAssertFalse(plan.suitsActivity)
        XCTAssertThrowsError(try plan.expanded()) { XCTAssertEqual($0 as? TrainingProblem, .sport) }
        XCTAssertNil(GuidedRun(plan, zones: .defaults))
        plan.adaptToActivity()
        let forecast = try plan.forecast()
        XCTAssertEqual(forecast.steps.count, 33)
        XCTAssertEqual(forecast.meters, 0)
        XCTAssertEqual(forecast.unknown, 15)
        XCTAssertTrue(forecast.steps.allSatisfy { $0.goal != .meters && $0.target != .pace && !$0.isProgressive })
        // La zone cardiaque se mesure aussi en musculation.
        XCTAssertEqual(forecast.steps.first?.target, .heartZone)
        XCTAssertNotNil(GuidedRun(plan, zones: .defaults))
    }

    func testWalkUsesItsOwnPaceAndNames() throws {
        var plan = TrainingProgram(name: "Marche", blocks: [.init(.free, .time, 660)])
        plan.setActivity(.walk)
        XCTAssertEqual(plan.easyPace, 660)
        XCTAssertEqual(try plan.forecast().meters, 1000, accuracy: 1e-6)
        XCTAssertEqual(try plan.expanded().first?.title, "Marche libre")
        plan.easyPace = 700
        plan.setActivity(.run)
        XCTAssertEqual(plan.easyPace, 700)
        XCTAssertEqual(try plan.expanded().first?.title, "Course libre")
    }

    func testReuseKeepsActivity() {
        var session = RunningSession(id: UUID(), startDate: epoch, endDate: epoch.addingTimeInterval(1800), sourceDevice: "Test")
        session.activeDuration = 1800
        session.activityTypeName = WorkoutSport.strength.activityName
        XCTAssertEqual(TrainingReview.reuse(session).activity, .strength)
        var log = StrengthLog(muscles: [.chest, .back])
        log.add(.init(muscle: .chest, reps: 10, kilos: 40)); log.add(.init(muscle: .chest, reps: 8, kilos: 45)); log.add(.init(muscle: .back, reps: 12))
        session.strength = log
        let copy = TrainingReview.reuse(session)
        XCTAssertEqual(copy.exercises?.map(\.muscle), [.chest, .back])
        XCTAssertEqual(copy.exercises?.first?.sets, [.init(reps: 10, kilos: 40), .init(reps: 8, kilos: 45)])
        XCTAssertNoThrow(try copy.expanded())
        session.activityTypeName = WorkoutSport.walk.activityName
        XCTAssertEqual(TrainingReview.reuse(session).activity, .walk)
        session.activityTypeName = WorkoutSport.run.activityName
        XCTAssertEqual(TrainingReview.reuse(session).activity, .run)
        session.locationTypeName = "Intérieur"
        XCTAssertEqual(TrainingReview.reuse(session).activity, .treadmill)
    }
}
