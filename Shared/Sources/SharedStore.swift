import Foundation
import TimerCore

/// App Group shared between the app and the widget extension.
/// Must match both `.entitlements` files and the App Group registered in the developer portal.
enum AppGroup {
    static let identifier = "group.com.naga.visualtimer"
}

/// Bookkeeping for AlarmKit alarms we scheduled (so we can pause/resume/cancel them).
struct AlarmRecord: Codable, Equatable {
    var token: String
    var countdownID: UUID?
    var fixedIDs: [UUID]
    var paused: Bool
    /// Sound file the alarms were scheduled with; a different current choice forces a rebuild.
    var sound: String? = nil

    static let empty = AlarmRecord(token: "", countdownID: nil, fixedIDs: [], paused: false)

    var allIDs: [UUID] { (countdownID.map { [$0] } ?? []) + fixedIDs }
}

/// Persistence in the App Group `UserDefaults` (iOS equivalent of the HTML `localStorage`).
/// The whole `TimerEngine` (settings + running state) is stored, so a running timer
/// survives app termination and the widgets read exactly the same state.
final class SharedStore: @unchecked Sendable {
    static let shared = SharedStore()

    private enum Key {
        static let engine = "visual-timer.engine.v1"
        static let needsReconcile = "visual-timer.needsReconcile"
        static let alarmRecord = "visual-timer.alarmRecord.v1"
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults? = UserDefaults(suiteName: AppGroup.identifier)) {
        // Falls back to standard defaults if the App Group is misconfigured (widgets will
        // then not see app state — see README "App Group").
        self.defaults = defaults ?? .standard
    }

    func loadEngine() -> TimerEngine {
        guard let data = defaults.data(forKey: Key.engine),
              let engine = try? JSONDecoder().decode(TimerEngine.self, from: data) else {
            return TimerEngine(config: TimerConfig())
        }
        return engine
    }

    func saveEngine(_ engine: TimerEngine) {
        if let data = try? JSONEncoder().encode(engine) {
            defaults.set(data, forKey: Key.engine)
        }
    }

    /// Set by the widget extension when it had to mutate state itself; tells the app
    /// to re-plan alarms/notifications/Live Activity on next activation.
    var needsReconcile: Bool {
        get { defaults.bool(forKey: Key.needsReconcile) }
        set { defaults.set(newValue, forKey: Key.needsReconcile) }
    }

    var alarmRecord: AlarmRecord {
        get {
            guard let data = defaults.data(forKey: Key.alarmRecord),
                  let record = try? JSONDecoder().decode(AlarmRecord.self, from: data) else { return .empty }
            return record
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.alarmRecord)
            }
        }
    }
}
