import Foundation

/// Which system facility fires the end-of-phase alerts.
public enum AlertBackend: String, Codable, Equatable, Sendable {
    /// AlarmKit (breaks through Silent / Focus, system alarm UI). Countdown & interval only.
    case alarmKit
    /// UNUserNotificationCenter local notifications (fallback, stopwatch limit).
    case localNotification
    case none
}

/// Which Live Activity should be visible.
public enum LiveActivityKind: String, Equatable, Sendable {
    /// The Live Activity AlarmKit creates for a countdown alarm (`AlarmAttributes`).
    case alarmKit
    /// Our own ActivityKit activity (`VisualTimerAttributes`).
    case activityKit
    case none
}

/// One alert to schedule.
public struct PlannedAlert: Equatable, Sendable {
    public var fireDate: Date
    public var phase: IntervalPhase
    public var cycle: Int
    /// Duration of the phase that ends at `fireDate` (for the 40-bar scale).
    public var phaseDuration: Double
    public var isFinal: Bool
    /// AlarmKit only: schedule as a countdown alarm (has a Live Activity) rather than a
    /// fixed-date alarm. Only the current phase is a countdown.
    public var startsCountdown: Bool
    public var title: String
    public var body: String
}

/// Desired external state for a given engine state. Produced by a pure function so the
/// policy (AlarmKit vs fallback, 8-hour Live Activity cap, notification caps) is unit-testable;
/// the app's schedulers just reconcile the system to this plan.
public struct AlertPlan: Equatable, Sendable {
    public var backend: AlertBackend
    public var alerts: [PlannedAlert]
    public var liveActivity: LiveActivityKind
    /// True when the timer is paused. With AlarmKit, `alerts.first` (if any) describes the
    /// countdown alarm that should exist in the paused state.
    public var isPaused: Bool
    public var playsSound: Bool
    /// `TimerEngine.scheduleToken` — unchanged across pause/resume.
    public var token: String
    /// ActivityKit `staleDate` (the moment the shown phase ends and the activity can no
    /// longer be correct without an update).
    public var liveActivityStaleDate: Date?
}

public enum AlertPlanner {
    /// ActivityKit/AlarmKit Live Activities are ended by the system after 8 hours.
    public static let liveActivityMaxDuration: TimeInterval = 8 * 3600
    /// iOS keeps at most 64 pending local notifications per app; leave headroom.
    public static let maxLocalNotifications = 60
    /// Conservative cap on simultaneously scheduled AlarmKit alarms (no documented limit
    /// was verified; the list is re-planned whenever a phase alarm is stopped).
    public static let maxAlarmKitAlarms = 24

    public static func plan(for engine: TimerEngine, at now: Date, alarmKitAuthorized: Bool) -> AlertPlan {
        let e = engine.advanced(to: now)
        var plan = AlertPlan(
            backend: .none,
            alerts: [],
            liveActivity: .none,
            isPaused: false,
            playsSound: e.config.sound,
            token: e.scheduleToken,
            liveActivityStaleDate: nil
        )
        guard e.hasStarted, !e.isFinished else { return plan }

        if e.mode == .stopwatch {
            // No alarm needed; ActivityKit Live Activity only. (The system still ends it after
            // 8 h — documented limitation; the app/widgets keep showing the right value.)
            plan.liveActivity = .activityKit
            plan.isPaused = e.isPaused
            if e.isRunning, let limit = e.stopwatchLimitDate {
                plan.backend = .localNotification
                plan.alerts = [PlannedAlert(
                    fireDate: limit, phase: .work, cycle: 1,
                    phaseDuration: TimeInterval(TimerConfig.maxSeconds), isFinal: true,
                    startsCountdown: false,
                    title: "ストップウォッチ上限",
                    body: "99:59:59 に達したため停止しました"
                )]
                plan.liveActivityStaleDate = limit
            }
            return plan
        }

        // Sound OFF means "end silently": AlarmKit always rings, so use silent notifications.
        let useAlarmKit = e.config.sound && alarmKitAuthorized
        plan.backend = useAlarmKit ? .alarmKit : .localNotification
        let remaining = e.rawRemaining(at: now)
        let fitsLiveActivity = remaining <= liveActivityMaxDuration

        if e.isPaused {
            plan.isPaused = true
            if useAlarmKit {
                if fitsLiveActivity {
                    let text = alertText(engine: e, phase: e.phase, cycle: e.cycle, isFinal: !hasNextPhase(e, phase: e.phase, cycle: e.cycle))
                    plan.alerts = [PlannedAlert(
                        fireDate: now.addingTimeInterval(remaining), phase: e.phase, cycle: e.cycle,
                        phaseDuration: e.total, isFinal: !hasNextPhase(e, phase: e.phase, cycle: e.cycle),
                        startsCountdown: true, title: text.title, body: text.body
                    )]
                    plan.liveActivity = .alarmKit
                }
            } else {
                plan.liveActivity = fitsLiveActivity ? .activityKit : .none
            }
            return plan
        }

        // Running.
        let segments = e.remainingSegments(at: now)
        let cap = useAlarmKit ? maxAlarmKitAlarms : maxLocalNotifications
        plan.alerts = segments.prefix(cap).enumerated().map { (item) -> PlannedAlert in
            let seg = item.element
            let text = alertText(engine: e, phase: seg.phase, cycle: seg.cycle, isFinal: seg.isFinal)
            return PlannedAlert(
                fireDate: seg.end, phase: seg.phase, cycle: seg.cycle,
                phaseDuration: seg.duration, isFinal: seg.isFinal,
                startsCountdown: useAlarmKit && item.offset == 0 && fitsLiveActivity,
                title: text.title, body: text.body
            )
        }
        if useAlarmKit {
            plan.liveActivity = fitsLiveActivity ? .alarmKit : .none
        } else {
            plan.liveActivity = fitsLiveActivity ? .activityKit : .none
            plan.liveActivityStaleDate = segments.first?.end
        }
        return plan
    }

    static func hasNextPhase(_ e: TimerEngine, phase: IntervalPhase, cycle: Int) -> Bool {
        e.mode == .interval && (phase == .rest || cycle < e.plan.cycles)
    }

    /// Title/body for the alert fired when (phase, cycle) ends.
    public static func alertText(engine e: TimerEngine, phase: IntervalPhase, cycle: Int, isFinal: Bool) -> (title: String, body: String) {
        if isFinal {
            if e.mode == .interval {
                return ("インターバル完了", "全 \(e.plan.cycles) サイクルが終了しました")
            }
            return ("タイマー終了", "設定した時間が経過しました")
        }
        if phase == .work {
            return ("作業終了 → 休憩", "REST \(cycle)/\(e.plan.cycles)（\(TimeFormat.hms(e.plan.rest))）")
        }
        return ("休憩終了 → 作業", "WORK \(cycle + 1)/\(e.plan.cycles)（\(TimeFormat.hms(e.plan.work))）")
    }
}
