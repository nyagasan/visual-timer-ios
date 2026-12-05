import Foundation
import AppIntents
import WidgetKit
import TimerCore
#if !WIDGET_EXTENSION
import AlarmKit
#endif

/// Commands that widgets / Live Activities / alarms can send.
enum TimerCommand: Sendable {
    case pause
    case resume
    case toggle
    case reset
    case alarmStopped(UUID?)
}

/// Routes intent commands.
///
/// All intents are `LiveActivityIntent`s, which the system runs **in the app's process**
/// (launching it in the background if needed) — so the app's `TimerCoordinator` performs
/// them and can also update AlarmKit / notifications / ActivityKit.
///
/// The file is compiled into the widget extension too (so `Button(intent:)` can reference
/// the types). If the system ever does run the intent in the extension, the
/// `WIDGET_EXTENSION` branch applies the pure state change to the shared store and flags
/// the app to reconcile alarms on its next activation.
enum TimerIntentRouter {
    @MainActor
    static func perform(_ command: TimerCommand) async {
        #if WIDGET_EXTENSION
        let store = SharedStore.shared
        var engine = store.loadEngine()
        let now = Date()
        switch command {
        case .pause: engine.pause(at: now)
        case .resume: engine.start(at: now)
        case .toggle: engine.toggle(at: now)
        case .reset: engine.reset()
        case .alarmStopped: engine.advance(to: now)
        }
        store.saveEngine(engine)
        store.needsReconcile = true
        WidgetCenter.shared.reloadAllTimelines()
        #else
        await TimerCoordinator.shared.handle(command)
        #endif
    }
}

struct PauseTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーを一時停止"

    init() {}

    func perform() async throws -> some IntentResult {
        await TimerIntentRouter.perform(.pause)
        return .result()
    }
}

struct ResumeTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーを再開"

    init() {}

    func perform() async throws -> some IntentResult {
        await TimerIntentRouter.perform(.resume)
        return .result()
    }
}

struct ToggleTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーを開始・停止"

    init() {}

    func perform() async throws -> some IntentResult {
        await TimerIntentRouter.perform(.toggle)
        return .result()
    }
}

struct ResetTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "タイマーをリセット"

    init() {}

    func perform() async throws -> some IntentResult {
        await TimerIntentRouter.perform(.reset)
        return .result()
    }
}

/// `stopIntent` of every AlarmKit alarm. Stops the ringing alarm, then lets the app
/// advance the interval and schedule the next phase's countdown alarm.
struct AlarmStoppedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "アラームを停止"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init() {
        self.alarmID = ""
    }

    init(alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() async throws -> some IntentResult {
        let id = UUID(uuidString: alarmID)
        #if !WIDGET_EXTENSION
        if let id {
            try? AlarmManager.shared.stop(id: id)
        }
        #endif
        await TimerIntentRouter.perform(.alarmStopped(id))
        return .result()
    }
}
