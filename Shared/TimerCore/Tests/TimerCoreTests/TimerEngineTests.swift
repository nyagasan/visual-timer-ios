import XCTest
import TimerCore

/// Fixed reference instant so every test is deterministic.
let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

final class TimerEngineTests: XCTestCase {

    // MARK: Defaults / config

    func testDefaultsMatchHTML() {
        let c = TimerConfig()
        XCTAssertEqual(c.mode, .countdown)
        XCTAssertEqual(c.down, 1500)
        XCTAssertEqual(c.work, 1500)
        XCTAssertEqual(c.rest, 300)
        XCTAssertEqual(c.cycles, 4)
        XCTAssertTrue(c.sound)
        XCTAssertFalse(c.reverse)
        let s = TimerEngine().snapshot(at: t0)
        XCTAssertEqual(s.timeText, "00:25:00")
        XCTAssertEqual(s.status, .ready)
        XCTAssertEqual(s.statusText, "TIMER · READY")
        XCTAssertEqual(s.percent, 100)
        XCTAssertEqual(s.primaryButtonTitle, "▶ スタート")
    }

    func testTolerantConfigDecoding() throws {
        let json = #"{"mode":"interval","work":600,"cycles":500,"unknown":1,"sound":"bogus"}"#
        let c = try JSONDecoder().decode(TimerConfig.self, from: Data(json.utf8))
        XCTAssertEqual(c.mode, .interval)
        XCTAssertEqual(c.work, 600)
        XCTAssertEqual(c.cycles, 99, "clamped to max")
        XCTAssertEqual(c.down, 1500, "missing key → default")
        XCTAssertTrue(c.sound, "invalid value → default")
    }

    func testEngineCodableRoundTrip() throws {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 3))
        e.start(at: t0)
        e.advance(to: at(70))
        e.pause(at: at(75))
        let data = try JSONEncoder().encode(e)
        let decoded = try JSONDecoder().decode(TimerEngine.self, from: data)
        XCTAssertEqual(decoded, e)
    }

    func testIntervalSummary() {
        let c = TimerConfig(work: 1500, rest: 300, cycles: 4)
        XCTAssertEqual(c.intervalTotalSeconds, 1500 * 4 + 300 * 3)
        XCTAssertEqual(c.intervalSummary, "合計 01:55:00（最終休憩なし）")
    }

    // MARK: Countdown

    func testCountdownDerivesFromDeadline() {
        var e = TimerEngine()
        e.start(at: t0)
        XCTAssertTrue(e.isRunning)
        XCTAssertEqual(e.endDate, at(1500))
        XCTAssertEqual(e.snapshot(at: at(0.5)).timeText, "00:25:00", "ceil like HTML")
        XCTAssertEqual(e.snapshot(at: at(1)).timeText, "00:24:59")
        XCTAssertEqual(e.snapshot(at: at(10)).remaining, 1490, accuracy: 1e-9)
        XCTAssertEqual(e.snapshot(at: at(10)).statusText, "TIMER · RUN")
        // Querying far in the future without ticking still yields the right answer (no drift).
        XCTAssertEqual(e.snapshot(at: at(1499.2)).timeText, "00:00:01")
    }

    func testCountdownFinishes() {
        var e = TimerEngine(config: TimerConfig(down: 60))
        e.start(at: t0)
        XCTAssertEqual(e.advance(to: at(59.9)), [])
        XCTAssertEqual(e.advance(to: at(61)), [.finished(at: at(60))])
        XCTAssertTrue(e.isFinished)
        XCTAssertFalse(e.isRunning)
        let s = e.snapshot(at: at(61))
        XCTAssertEqual(s.status, .finished)
        XCTAssertEqual(s.timeText, "00:00:00")
        XCTAssertEqual(s.percent, 0)
        XCTAssertEqual(s.primaryButtonTitle, "▶ もう一度")
        XCTAssertEqual(s.hint, "計測終了")
        // Further advances emit nothing.
        XCTAssertEqual(e.advance(to: at(100)), [])
        // Start after finish restarts from the full duration.
        e.start(at: at(200))
        XCTAssertEqual(e.snapshot(at: at(200)).remaining, 60, accuracy: 1e-9)
        XCTAssertTrue(e.isRunning)
    }

    func testPauseResumeShiftsDeadline() {
        var e = TimerEngine(config: TimerConfig(down: 1500))
        e.start(at: t0)
        e.toggle(at: at(100)) // pause
        XCTAssertTrue(e.isPaused)
        XCTAssertEqual(e.snapshot(at: at(900)).remaining, 1400, accuracy: 1e-9, "frozen while paused")
        XCTAssertEqual(e.snapshot(at: at(900)).status, .paused)
        XCTAssertEqual(e.snapshot(at: at(900)).primaryButtonTitle, "▶ 再開")
        let tokenBefore = e.scheduleToken
        e.toggle(at: at(1000)) // resume
        XCTAssertEqual(e.scheduleToken, tokenBefore, "pause/resume keeps the alarm identity")
        XCTAssertEqual(e.snapshot(at: at(1000)).remaining, 1400, accuracy: 1e-9)
        XCTAssertEqual(e.snapshot(at: at(1100)).remaining, 1300, accuracy: 1e-9)
        XCTAssertEqual(e.endDate, at(2400))
    }

    func testPausedAtFullDurationReadsReady() {
        // HTML shows READY whenever the value equals the start value, even if paused.
        var e = TimerEngine(config: TimerConfig(down: 60))
        e.start(at: t0)
        e.pause(at: at(0))
        XCTAssertEqual(e.snapshot(at: at(5)).status, .ready)
    }

    func testPauseProcessesPassedDeadlineFirst() {
        var e = TimerEngine(config: TimerConfig(down: 10))
        e.start(at: t0)
        XCTAssertEqual(e.pause(at: at(20)), [.finished(at: at(10))])
        XCTAssertTrue(e.isFinished)
        XCTAssertFalse(e.isPaused)
    }

    // MARK: Adjust

    func testAdjustWhileRunning() {
        var e = TimerEngine(config: TimerConfig(down: 1500))
        e.start(at: t0)
        e.adjust(by: 60, at: at(10))
        XCTAssertEqual(e.remaining(at: at(10)), 1550, accuracy: 1e-9)
        XCTAssertEqual(e.total, 1560, "total = max(remain, total + d)")
        XCTAssertEqual(e.config.down, 1500, "running adjust does not change the setting")
    }

    func testAdjustWhileRunningClampsToOneSecond() {
        var e = TimerEngine(config: TimerConfig(down: 100))
        e.start(at: t0)
        e.adjust(by: -60, at: at(70))
        XCTAssertEqual(e.remaining(at: at(70)), 1, accuracy: 1e-9)
        XCTAssertEqual(e.total, 40)
        XCTAssertTrue(e.isRunning)
    }

    func testAdjustWhileRunningBumpsToken() {
        var e = TimerEngine()
        e.start(at: t0)
        let token = e.scheduleToken
        e.adjust(by: 300, at: at(1))
        XCTAssertNotEqual(e.scheduleToken, token)
    }

    func testAdjustWhenIdleChangesSetting() {
        var e = TimerEngine(config: TimerConfig(down: 300))
        e.adjust(by: 600, at: t0)
        XCTAssertEqual(e.config.down, 900)
        XCTAssertEqual(e.snapshot(at: t0).status, .ready)
        e.adjust(by: -60, at: t0)
        XCTAssertEqual(e.config.down, 840)
        // Lower clamp: 1 second.
        var small = TimerEngine(config: TimerConfig(down: 30))
        small.adjust(by: -60, at: t0)
        XCTAssertEqual(small.config.down, 1)
    }

    func testAdjustWhenPausedUsesRemainingAndResets() {
        var e = TimerEngine(config: TimerConfig(down: 600))
        e.start(at: t0)
        e.pause(at: at(100))
        e.adjust(by: 60, at: at(200))
        XCTAssertEqual(e.config.down, 560)
        XCTAssertFalse(e.hasStarted)
    }

    func testAdjustAfterFinishUsesTotal() {
        var e = TimerEngine(config: TimerConfig(down: 60))
        e.start(at: t0)
        e.advance(to: at(61))
        e.adjust(by: 60, at: at(62))
        XCTAssertEqual(e.config.down, 120)
    }

    func testAdjustIgnoredInStopwatch() {
        var e = TimerEngine(config: TimerConfig(mode: .stopwatch, down: 300))
        e.adjust(by: 600, at: t0)
        XCTAssertEqual(e.config.down, 300)
    }

    // MARK: setTime / presets / digits / mode

    func testSetTimeClamps() {
        var e = TimerEngine()
        e.setTime(0)
        XCTAssertEqual(e.config.down, 1)
        e.setTime(1_000_000)
        XCTAssertEqual(e.config.down, TimerConfig.maxSeconds)
    }

    func testPresetTargetsWorkInIntervalMode() {
        var e = TimerEngine(config: TimerConfig(mode: .interval))
        e.applyPreset(minutes: 10)
        XCTAssertEqual(e.config.work, 600)
        XCTAssertEqual(e.config.down, 1500)
    }

    func testSetTimeIgnoredWhileRunning() {
        var e = TimerEngine()
        e.start(at: t0)
        e.applyPreset(minutes: 1)
        XCTAssertEqual(e.config.down, 1500)
        XCTAssertTrue(e.isRunning)
    }

    func testCommitDigitsCapsMinutesAndSeconds() {
        var e = TimerEngine()
        e.commitDigits(hours: 1, minutes: 75, seconds: 99)
        XCTAssertEqual(e.config.down, 3600 + 59 * 60 + 59)
        e.commitDigits(hours: 99, minutes: 59, seconds: 59)
        XCTAssertEqual(e.config.down, TimerConfig.maxSeconds)
        XCTAssertEqual(e.snapshot(at: t0).timeText, "99:59:59")
    }

    func testDigitsEditability() {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 10, rest: 10, cycles: 2))
        XCTAssertTrue(e.canEditDigits)
        e.start(at: t0)
        XCTAssertFalse(e.canEditDigits, "running")
        e.pause(at: at(12)) // in rest
        XCTAssertEqual(e.phase, .rest)
        XCTAssertFalse(e.canEditDigits, "rest phase")
        e.setMode(.stopwatch)
        XCTAssertFalse(e.canEditDigits, "stopwatch")
    }

    func testModeChangeIgnoredWhileRunningAndResetsOtherwise() {
        var e = TimerEngine()
        e.start(at: t0)
        e.setMode(.stopwatch)
        XCTAssertEqual(e.mode, .countdown)
        e.pause(at: at(5))
        e.setMode(.interval)
        XCTAssertEqual(e.mode, .interval)
        XCTAssertFalse(e.hasStarted)
        XCTAssertEqual(e.total, 1500)
    }

    func testSoundAndReverseDoNotReset() {
        var e = TimerEngine()
        e.start(at: t0)
        e.setSound(false)
        e.setReverse(true)
        XCTAssertTrue(e.isRunning)
        XCTAssertFalse(e.config.sound)
        XCTAssertTrue(e.config.reverse)
        XCTAssertEqual(e.config.directionLabel, "左から右 →")
    }

    func testIntervalSettingsClamp() {
        var e = TimerEngine(config: TimerConfig(mode: .interval))
        e.setInterval(workMinutes: 0, restMinutes: 5000, cycles: 0)
        XCTAssertEqual(e.config.work, 60)
        XCTAssertEqual(e.config.rest, 999 * 60)
        XCTAssertEqual(e.config.cycles, 1)
    }

    // MARK: Interval

    func testIntervalSequenceHasNoFinalRest() {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 2))
        e.start(at: t0)
        XCTAssertEqual(e.snapshot(at: at(10)).phaseLabel, "WORK 1/2")
        XCTAssertEqual(e.snapshot(at: at(10)).statusText, "WORK · RUN")
        XCTAssertEqual(e.snapshot(at: at(65)).phaseLabel, "REST 1/2")
        XCTAssertEqual(e.snapshot(at: at(65)).remaining, 25, accuracy: 1e-9)
        XCTAssertEqual(e.snapshot(at: at(95)).phaseLabel, "WORK 2/2")
        XCTAssertEqual(e.snapshot(at: at(95)).remaining, 55, accuracy: 1e-9)
        // Catch-up after a long suspension: all boundaries reported, chained from deadlines.
        let events = e.advance(to: at(500))
        XCTAssertEqual(events, [
            .phaseEnded(.work, cycle: 1, at: at(60)),
            .phaseEnded(.rest, cycle: 1, at: at(90)),
            .finished(at: at(150)),
        ])
        XCTAssertTrue(e.isFinished)
        XCTAssertEqual(e.phase, .work)
        XCTAssertEqual(e.cycle, 2)
    }

    func testIntervalSingleCycleIsJustWork() {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 1))
        e.start(at: t0)
        XCTAssertEqual(e.advance(to: at(60)), [.finished(at: at(60))])
    }

    func testIntervalSettingsChangeDoesNotAffectRunningPlan() {
        var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 2))
        e.start(at: t0)
        e.setInterval(restMinutes: 10) // ignored while running
        XCTAssertEqual(e.config.rest, 30)
        e.advance(to: at(61))
        XCTAssertEqual(e.total, 30)
    }

    func testRemainingSegments() {
        let e: TimerEngine = {
            var e = TimerEngine(config: TimerConfig(mode: .interval, work: 60, rest: 30, cycles: 3))
            e.start(at: t0)
            return e
        }()
        let segs = e.remainingSegments(at: at(70)) // in REST 1
        XCTAssertEqual(segs.map(\.phase), [.rest, .work, .rest, .work])
        XCTAssertEqual(segs.map(\.cycle), [1, 2, 2, 3])
        XCTAssertEqual(segs.map(\.end), [at(90), at(150), at(180), at(240)])
        XCTAssertEqual(segs.map(\.isFinal), [false, false, false, true])
        XCTAssertEqual(segs[0].start, at(60))
        XCTAssertEqual(e.timelineDates(after: at(70)), [at(90), at(150), at(180), at(240)])
        XCTAssertEqual(e.timelineDates(after: at(70), limit: 2), [at(90), at(150)])
    }

    func testNoSegmentsWhenNotRunning() {
        var e = TimerEngine()
        XCTAssertTrue(e.remainingSegments(at: t0).isEmpty)
        e.start(at: t0)
        e.pause(at: at(1))
        XCTAssertTrue(e.remainingSegments(at: at(2)).isEmpty)
    }

    // MARK: Stopwatch

    func testStopwatch() {
        var e = TimerEngine(config: TimerConfig(mode: .stopwatch, down: 100))
        let ready = e.snapshot(at: t0)
        XCTAssertEqual(ready.timeText, "00:00:00")
        XCTAssertEqual(ready.status, .ready)
        XCTAssertEqual(ready.percent, 0)
        XCTAssertEqual(ready.statusText, "COUNT UP · READY")
        XCTAssertEqual(ready.hint, "経過時間を計測")
        e.start(at: t0)
        let s = e.snapshot(at: at(25.9))
        XCTAssertEqual(s.timeText, "00:00:25", "floor like HTML")
        XCTAssertEqual(s.percent, 26, "fills over config.down (HTML quirk)")
        XCTAssertEqual(e.snapshot(at: at(500)).fraction, 1)
        e.pause(at: at(30))
        e.start(at: at(100))
        XCTAssertEqual(e.elapsed(at: at(110)), 40, accuracy: 1e-9)
    }

    func testStopwatchStopsAtMax() {
        var e = TimerEngine(config: TimerConfig(mode: .stopwatch))
        e.start(at: t0)
        let limit = at(Double(TimerConfig.maxSeconds))
        XCTAssertEqual(e.stopwatchLimitDate, limit)
        XCTAssertEqual(e.timelineDates(after: at(1)), [limit])
        XCTAssertEqual(e.advance(to: limit.addingTimeInterval(5)), [.finished(at: limit)])
        XCTAssertEqual(e.snapshot(at: limit.addingTimeInterval(10)).timeText, "99:59:59")
        XCTAssertEqual(e.snapshot(at: limit.addingTimeInterval(10)).status, .finished)
    }

    // MARK: Bars / percent

    func testBarFillLeftToRightDepletion() {
        // fraction 0.5 → first 20 bars full, rest empty (fill anchored left).
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 0, reverse: false), 1)
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 19, reverse: false), 1)
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 20, reverse: false), 0)
        // Partial bar.
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5125, index: 20, reverse: false), 0.5, accuracy: 1e-9)
    }

    func testBarFillReversed() {
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 39, reverse: true), 1)
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 20, reverse: true), 1)
        XCTAssertEqual(TimerSnapshot.barFill(fraction: 0.5, index: 19, reverse: true), 0)
    }

    func testPercentRounding() {
        // 7/8 = 0.875 is exact in binary, so 87.5 rounds half-up to 88 like Math.round.
        var e = TimerEngine(config: TimerConfig(down: 8))
        e.start(at: t0)
        XCTAssertEqual(e.snapshot(at: at(1)).percent, 88)
        XCTAssertEqual(e.snapshot(at: at(2)).percent, 75)
    }

    func testTimeFormat() {
        XCTAssertEqual(TimeFormat.hms(0), "00:00:00")
        XCTAssertEqual(TimeFormat.hms(3661), "01:01:01")
        XCTAssertEqual(TimeFormat.hms(TimerConfig.maxSeconds), "99:59:59")
        XCTAssertEqual(TimeFormat.ceilSeconds(1499.9999999), 1500)
        XCTAssertEqual(TimeFormat.ceilSeconds(1499.5), 1500)
        XCTAssertEqual(TimeFormat.ceilSeconds(1500.0000001), 1500)
        XCTAssertEqual(TimeFormat.floorSeconds(24.9999999), 25)
    }
}
