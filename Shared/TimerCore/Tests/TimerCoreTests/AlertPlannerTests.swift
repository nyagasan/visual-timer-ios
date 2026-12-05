import XCTest
import TimerCore

final class AlertPlannerTests: XCTestCase {

    private func running(_ config: TimerConfig) -> TimerEngine {
        var e = TimerEngine(config: config)
        e.start(at: t0)
        return e
    }

    func testReadyAndFinishedPlanNothing() {
        let ready = AlertPlanner.plan(for: TimerEngine(), at: t0, alarmKitAuthorized: true)
        XCTAssertEqual(ready.backend, .none)
        XCTAssertEqual(ready.liveActivity, .none)
        XCTAssertTrue(ready.alerts.isEmpty)

        let e = running(TimerConfig(down: 10))
        let finished = AlertPlanner.plan(for: e, at: at(20), alarmKitAuthorized: true)
        XCTAssertEqual(finished.backend, .none)
        XCTAssertEqual(finished.liveActivity, .none)
    }

    func testCountdownWithAlarmKit() {
        let e = running(TimerConfig(down: 1500))
        let p = AlertPlanner.plan(for: e, at: at(100), alarmKitAuthorized: true)
        XCTAssertEqual(p.backend, .alarmKit)
        XCTAssertEqual(p.liveActivity, .alarmKit)
        XCTAssertEqual(p.alerts.count, 1)
        XCTAssertEqual(p.alerts[0].fireDate, at(1500))
        XCTAssertTrue(p.alerts[0].startsCountdown)
        XCTAssertTrue(p.alerts[0].isFinal)
        XCTAssertEqual(p.alerts[0].title, "タイマー終了")
    }

    func testFallbackWhenAlarmKitNotAuthorized() {
        let e = running(TimerConfig(down: 1500))
        let p = AlertPlanner.plan(for: e, at: at(100), alarmKitAuthorized: false)
        XCTAssertEqual(p.backend, .localNotification)
        XCTAssertEqual(p.liveActivity, .activityKit)
        XCTAssertFalse(p.alerts[0].startsCountdown)
        XCTAssertEqual(p.liveActivityStaleDate, at(1500))
        XCTAssertTrue(p.playsSound)
    }

    func testSoundOffUsesSilentNotifications() {
        let e = running(TimerConfig(down: 1500, sound: false))
        let p = AlertPlanner.plan(for: e, at: at(1), alarmKitAuthorized: true)
        XCTAssertEqual(p.backend, .localNotification)
        XCTAssertFalse(p.playsSound)
    }

    func testOverEightHoursDegradesToNoLiveActivity() {
        let e = running(TimerConfig(down: 9 * 3600))
        let ak = AlertPlanner.plan(for: e, at: t0, alarmKitAuthorized: true)
        XCTAssertEqual(ak.backend, .alarmKit)
        XCTAssertEqual(ak.liveActivity, .none)
        XCTAssertFalse(ak.alerts[0].startsCountdown, "fixed-date alarm, no countdown Live Activity")

        let fb = AlertPlanner.plan(for: e, at: t0, alarmKitAuthorized: false)
        XCTAssertEqual(fb.backend, .localNotification)
        XCTAssertEqual(fb.liveActivity, .none)
        XCTAssertEqual(fb.alerts.count, 1)

        // Once under 8 h remaining, the Live Activity comes back.
        let later = AlertPlanner.plan(for: e, at: at(3600 + 1), alarmKitAuthorized: true)
        XCTAssertEqual(later.liveActivity, .alarmKit)
    }

    func testIntervalPlansEveryBoundaryOnlyFirstIsCountdown() {
        let e = running(TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 3))
        let p = AlertPlanner.plan(for: e, at: at(10), alarmKitAuthorized: true)
        XCTAssertEqual(p.alerts.map(\.fireDate), [at(60), at(90), at(150), at(180), at(240)])
        XCTAssertEqual(p.alerts.map(\.startsCountdown), [true, false, false, false, false])
        XCTAssertEqual(p.alerts.map(\.isFinal), [false, false, false, false, true])
        XCTAssertEqual(p.alerts[0].title, "作業終了 → 休憩")
        XCTAssertEqual(p.alerts[1].title, "休憩終了 → 作業")
        XCTAssertEqual(p.alerts[4].title, "インターバル完了")
        XCTAssertEqual(p.alerts[1].phaseDuration, 30, accuracy: 1e-9)
    }

    func testNotificationCap() {
        let e = running(TimerConfig(mode: .interval, work: 60, rest: 60, cycles: 99))
        let fb = AlertPlanner.plan(for: e, at: t0, alarmKitAuthorized: false)
        XCTAssertEqual(fb.alerts.count, AlertPlanner.maxLocalNotifications)
        let ak = AlertPlanner.plan(for: e, at: t0, alarmKitAuthorized: true)
        XCTAssertEqual(ak.alerts.count, AlertPlanner.maxAlarmKitAlarms)
    }

    func testPausedPlans() {
        var e = running(TimerConfig(down: 600))
        e.pause(at: at(100))
        let ak = AlertPlanner.plan(for: e, at: at(200), alarmKitAuthorized: true)
        XCTAssertTrue(ak.isPaused)
        XCTAssertEqual(ak.backend, .alarmKit)
        XCTAssertEqual(ak.liveActivity, .alarmKit)
        XCTAssertEqual(ak.alerts.count, 1, "describes the countdown alarm to keep (paused)")
        XCTAssertEqual(ak.alerts[0].fireDate, at(700))

        let fb = AlertPlanner.plan(for: e, at: at(200), alarmKitAuthorized: false)
        XCTAssertTrue(fb.isPaused)
        XCTAssertTrue(fb.alerts.isEmpty, "no notifications while paused")
        XCTAssertEqual(fb.liveActivity, .activityKit)
    }

    func testTokenStableAcrossPauseResume() {
        var e = running(TimerConfig(down: 600))
        let a = AlertPlanner.plan(for: e, at: at(1), alarmKitAuthorized: true).token
        e.pause(at: at(2))
        let b = AlertPlanner.plan(for: e, at: at(3), alarmKitAuthorized: true).token
        e.start(at: at(4))
        let c = AlertPlanner.plan(for: e, at: at(5), alarmKitAuthorized: true).token
        XCTAssertEqual(a, b)
        XCTAssertEqual(b, c)
    }

    func testTokenChangesOnPhaseChange() {
        let e = running(TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 2))
        let a = AlertPlanner.plan(for: e, at: at(10), alarmKitAuthorized: true).token
        let b = AlertPlanner.plan(for: e, at: at(70), alarmKitAuthorized: true).token
        XCTAssertNotEqual(a, b)
    }

    func testStopwatchUsesActivityKitAndLimitNotification() {
        let e = running(TimerConfig(mode: .stopwatch))
        let p = AlertPlanner.plan(for: e, at: at(5), alarmKitAuthorized: true)
        XCTAssertEqual(p.liveActivity, .activityKit)
        XCTAssertEqual(p.backend, .localNotification)
        XCTAssertEqual(p.alerts.first?.fireDate, e.stopwatchLimitDate)
    }
}

final class LiveTimerStateTests: XCTestCase {

    func testRunningCountdownRanges() {
        var e = TimerEngine(config: TimerConfig(down: 600))
        e.start(at: t0)
        let s = LiveTimerState(engine: e, at: at(100))
        XCTAssertEqual(s.status, .running)
        XCTAssertEqual(s.timerRange, at(0)...at(600))
        XCTAssertEqual(s.progressRange, at(0)...at(600))
        XCTAssertTrue(s.countsDown)
        XCTAssertEqual(s.phaseLabel, "COUNTDOWN")
    }

    func testRunningStopwatchRanges() {
        var e = TimerEngine(config: TimerConfig(mode: .stopwatch, down: 300))
        e.start(at: t0)
        let s = LiveTimerState(engine: e, at: at(10))
        XCTAssertFalse(s.countsDown)
        XCTAssertEqual(s.progressRange, at(0)...at(300))
        XCTAssertEqual(s.timerRange?.upperBound, at(Double(TimerConfig.maxSeconds)))
    }

    func testPausedStateIsFrozen() {
        var e = TimerEngine(config: TimerConfig(down: 600))
        e.start(at: t0)
        e.pause(at: at(150))
        let s = LiveTimerState(engine: e, at: at(400))
        XCTAssertEqual(s.status, .paused)
        XCTAssertNil(s.timerRange)
        XCTAssertEqual(s.frozenText, "00:07:30")
        XCTAssertEqual(s.frozenFraction, 0.75, accuracy: 1e-9)
    }

    func testIntervalNextPhaseLabel() {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 2))
        e.start(at: t0)
        XCTAssertEqual(LiveTimerState(engine: e, at: at(1)).nextPhaseLabel, "REST 1/2")
        XCTAssertEqual(LiveTimerState(engine: e, at: at(70)).nextPhaseLabel, "WORK 2/2")
        XCTAssertNil(LiveTimerState(engine: e, at: at(100)).nextPhaseLabel)
    }

    /// ActivityKit rejects content states above 4 KB.
    func testEncodedSizeWellUnder4KB() throws {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 359_999, rest: 359_999, cycles: 99))
        e.start(at: t0)
        let data = try JSONEncoder().encode(LiveTimerState(engine: e, at: at(1)))
        XCTAssertLessThan(data.count, 512)
    }
}
