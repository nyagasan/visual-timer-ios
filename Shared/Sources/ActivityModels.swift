import Foundation
import ActivityKit
import AlarmKit
import TimerCore

/// ActivityKit attributes for the stopwatch and for the countdown/interval fallback
/// (used when AlarmKit is not authorised or the end sound is off).
/// The content state is the tiny, date-only `LiveTimerState` (≪ 4 KB).
struct VisualTimerAttributes: ActivityAttributes {
    typealias ContentState = LiveTimerState
}

/// Metadata attached to every AlarmKit alarm so the AlarmKit Live Activity can draw
/// the same LCD + 40-bar UI. Static per alarm; a new alarm is scheduled per phase.
struct VisualTimerAlarmMetadata: AlarmMetadata {
    var mode: TimerMode
    var phase: IntervalPhase
    var cycle: Int
    var cycles: Int
    /// Full duration of the phase this alarm ends (bar scale) — may exceed the
    /// countdown duration when the alarm was (re)scheduled mid-phase.
    var phaseTotal: Double
    var reverse: Bool
    var isFinal: Bool
}

extension LiveTimerState {
    /// Builds the common render model from AlarmKit's presentation state.
    init(alarmState: AlarmPresentationState, metadata: VisualTimerAlarmMetadata?) {
        let meta = metadata ?? VisualTimerAlarmMetadata(
            mode: .countdown, phase: .work, cycle: 1, cycles: 1,
            phaseTotal: 1, reverse: false, isFinal: true
        )
        var phaseEnd: Date?
        var frozen: Double = 0
        var status: DisplayStatus = .finished
        var total = meta.phaseTotal

        switch alarmState.mode {
        case .countdown(let countdown):
            phaseEnd = countdown.fireDate
            status = .running
            total = max(total, countdown.totalCountdownDuration)
            frozen = max(0, countdown.fireDate.timeIntervalSinceNow)
        case .paused(let paused):
            status = .paused
            total = max(total, paused.totalCountdownDuration)
            frozen = max(0, paused.totalCountdownDuration - paused.previouslyElapsedDuration)
        case .alert:
            status = .finished
            frozen = 0
        @unknown default:
            status = .finished
        }

        self.init(
            mode: meta.mode,
            phase: meta.phase,
            cycle: meta.cycle,
            cycles: meta.cycles,
            phaseTotal: total,
            phaseEnd: phaseEnd,
            stopwatchStart: nil,
            frozenSeconds: frozen,
            status: status,
            reverse: meta.reverse,
            hasNextPhase: !meta.isFinal
        )
    }
}
