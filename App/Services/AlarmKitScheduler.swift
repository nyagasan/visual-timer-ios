import Foundation
import SwiftUI
import ActivityKit
import AlarmKit
import TimerCore

/// Our own view of AlarmKit authorisation (keeps AlarmKit types out of the views).
enum AlarmAuthorization: Equatable {
    case notDetermined
    case authorized
    case denied
}

/// Reconciles AlarmKit with an `AlertPlan`.
///
/// - The *current* phase is a **countdown alarm**: AlarmKit shows it as a Live Activity
///   (lock screen / Dynamic Island / StandBy / Apple Watch) rendered by
///   `AlarmLiveActivity` in the widget extension with the 40-bar UI.
/// - Later interval boundaries are **fixed-date alarms** so they still ring if the app
///   never runs again. When a phase alarm is stopped, `AlarmStoppedIntent` wakes the app,
///   which re-plans: the new current phase becomes a countdown alarm.
/// - Pause/resume keep the same countdown alarm (`AlarmManager.pause/resume`) so its
///   Live Activity switches to the paused presentation instead of disappearing.
@MainActor
final class AlarmKitScheduler {
    private let manager = AlarmManager.shared
    private let store: SharedStore

    init(store: SharedStore) {
        self.store = store
    }

    var authorization: AlarmAuthorization {
        switch manager.authorizationState {
        case .authorized: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    func requestAuthorization() async -> AlarmAuthorization {
        do {
            let state = try await manager.requestAuthorization()
            return state == .authorized ? .authorized : .denied
        } catch {
            return authorization
        }
    }

    /// Current alarms keyed by id.
    func currentAlarms() -> [UUID: Alarm] {
        let list = (try? manager.alarms) ?? []
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func apply(_ plan: AlertPlan, engine: TimerEngine) async {
        var record = store.alarmRecord
        let existing = currentAlarms()
        let soundName = SoundLibrary.shared.selectedFileName
        // A different sound than the one the alarms were scheduled with means "rebuild".
        let sameSession = !record.token.isEmpty && record.token == plan.token && record.sound == soundName
        let countdownAlive = record.countdownID.map { existing[$0] != nil } ?? false

        guard let first = plan.alerts.first else {
            cancelAll()
            return
        }

        if plan.isPaused {
            if sameSession, countdownAlive, let id = record.countdownID {
                if !record.paused {
                    try? manager.pause(id: id)
                    record.paused = true
                }
                cancel(record.fixedIDs)
                record.fixedIDs = []
                store.alarmRecord = record
                return
            }
            // Cold path (e.g. app relaunched while paused): recreate the countdown and pause it
            // so the paused Live Activity is shown.
            cancelAll()
            if first.startsCountdown, let id = await schedule(first, engine: engine) {
                try? manager.pause(id: id)
                store.alarmRecord = AlarmRecord(token: plan.token, countdownID: id, fixedIDs: [], paused: true, sound: soundName)
            }
            return
        }

        if sameSession {
            if record.paused, countdownAlive, let id = record.countdownID {
                // Resume: same countdown alarm; later boundaries were cancelled on pause and
                // have shifted, so recreate them.
                try? manager.resume(id: id)
                record.paused = false
                cancel(record.fixedIDs)
                var fixed: [UUID] = []
                for alert in plan.alerts.dropFirst() {
                    if let newID = await schedule(alert, engine: engine) { fixed.append(newID) }
                }
                record.fixedIDs = fixed
                store.alarmRecord = record
                return
            }
            if !record.paused, !record.allIDs.isEmpty, record.allIDs.allSatisfy({ existing[$0] != nil }) {
                return // already in place
            }
        }

        // Rebuild from scratch.
        cancelAll()
        var newRecord = AlarmRecord(token: plan.token, countdownID: nil, fixedIDs: [], paused: false, sound: soundName)
        for alert in plan.alerts {
            guard let id = await schedule(alert, engine: engine) else { continue }
            if alert.startsCountdown {
                newRecord.countdownID = id
            } else {
                newRecord.fixedIDs.append(id)
            }
        }
        store.alarmRecord = newRecord
    }

    /// Cancels every alarm of this app **except ones currently ringing** — those stay until
    /// the user stops them (otherwise a foreground tick at the phase boundary would silence
    /// the alarm the moment it fires).
    func cancelAll() {
        for (id, alarm) in currentAlarms() where alarm.state != .alerting {
            try? manager.cancel(id: id)
        }
        store.alarmRecord = .empty
    }

    private func cancel(_ ids: [UUID]) {
        let existing = currentAlarms()
        for id in ids where existing[id]?.state != .alerting {
            try? manager.cancel(id: id)
        }
    }

    private func schedule(_ alert: PlannedAlert, engine: TimerEngine) async -> UUID? {
        let id = UUID()
        let metadata = VisualTimerAlarmMetadata(
            mode: engine.mode,
            phase: alert.phase,
            cycle: alert.cycle,
            cycles: engine.plan.cycles,
            phaseTotal: alert.phaseDuration,
            reverse: engine.config.reverse,
            isFinal: alert.isFinal
        )

        let stopButton = AlarmButton(text: "停止", textColor: .white, systemImageName: "stop.fill")
        let alertPresentation = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alert.title),
            stopButton: stopButton
        )

        let presentation: AlarmPresentation
        if alert.startsCountdown {
            let phaseTitle = engine.mode == .interval
                ? "\(alert.phase.label) \(alert.cycle)/\(engine.plan.cycles)"
                : "Visual Timer"
            let countdown = AlarmPresentation.Countdown(
                title: LocalizedStringResource(stringLiteral: phaseTitle),
                pauseButton: AlarmButton(text: "一時停止", textColor: .white, systemImageName: "pause.fill")
            )
            let paused = AlarmPresentation.Paused(
                title: "一時停止中",
                resumeButton: AlarmButton(text: "再開", textColor: .white, systemImageName: "play.fill")
            )
            presentation = AlarmPresentation(alert: alertPresentation, countdown: countdown, paused: paused)
        } else {
            presentation = AlarmPresentation(alert: alertPresentation)
        }

        let attributes = AlarmAttributes<VisualTimerAlarmMetadata>(
            presentation: presentation,
            metadata: metadata,
            tintColor: Palette.selectedEdge
        )
        let sound: AlertConfiguration.AlertSound = .named(SoundLibrary.shared.selectedFileName)

        let configuration: AlarmManager.AlarmConfiguration<VisualTimerAlarmMetadata>
        if alert.startsCountdown {
            let duration = max(1, alert.fireDate.timeIntervalSinceNow)
            configuration = AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(preAlert: duration, postAlert: nil),
                schedule: nil,
                attributes: attributes,
                stopIntent: AlarmStoppedIntent(alarmID: id),
                secondaryIntent: nil,
                sound: sound
            )
        } else {
            configuration = AlarmManager.AlarmConfiguration(
                countdownDuration: nil,
                schedule: .fixed(alert.fireDate),
                attributes: attributes,
                stopIntent: AlarmStoppedIntent(alarmID: id),
                secondaryIntent: nil,
                sound: sound
            )
        }

        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
            return id
        } catch {
            return nil
        }
    }
}
