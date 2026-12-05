import Foundation
import Observation
import WidgetKit
import AlarmKit
import TimerCore

/// App-side owner of the `TimerEngine`.
///
/// - Views read `snapshot` (derived from engine + `now`) and call the command methods.
/// - Every mutation is persisted to the App Group, widget timelines are reloaded, and the
///   external world (AlarmKit / notifications / ActivityKit) is reconciled to the pure
///   `AlertPlanner` output. Reconciliations are serialised on a task chain.
/// - `tick()` only refreshes `now` and processes passed deadlines; it never adds/subtracts time.
@MainActor
@Observable
final class TimerCoordinator {
    static let shared = TimerCoordinator()

    private(set) var engine: TimerEngine
    private(set) var now = Date()
    private(set) var alarmAuthorization: AlarmAuthorization = .notDetermined
    private(set) var activeBackend: AlertBackend = .none
    private(set) var isAppActive = false

    @ObservationIgnored private let store: SharedStore
    @ObservationIgnored private let alarms: AlarmKitScheduler
    @ObservationIgnored private let notifications = NotificationScheduler()
    @ObservationIgnored private let liveActivities = LiveActivityController()
    @ObservationIgnored private let beeper = BeepPlayer()
    @ObservationIgnored private var syncChain: Task<Void, Never>?
    @ObservationIgnored private var alarmObservation: Task<Void, Never>?

    private static let notificationsRequestedKey = "visual-timer.notificationsRequested"

    init(store: SharedStore = .shared) {
        self.store = store
        self.engine = store.loadEngine()
        self.alarms = AlarmKitScheduler(store: store)
        self.alarmAuthorization = alarms.authorization
        // Alarms and notifications already scheduled keep the old sound until they are rebuilt.
        SoundLibrary.shared.onSelectionChange = { [weak self] in self?.scheduleSync() }
    }

    var snapshot: TimerSnapshot { engine.snapshot(at: now) }
    var config: TimerConfig { engine.config }

    // MARK: - Lifecycle

    /// Called once at launch.
    func launch() {
        beeper.prepare()
        observeAlarmUpdates()
        tick()
        scheduleSync()
    }

    func sceneDidBecomeActive() {
        isAppActive = true
        if store.needsReconcile {
            // The widget extension mutated the stored state itself.
            engine = store.loadEngine()
            store.needsReconcile = false
        }
        alarmAuthorization = alarms.authorization
        tick()
        scheduleSync()
    }

    func sceneDidLeaveForeground() {
        isAppActive = false
        store.saveEngine(engine)
    }

    // MARK: - Clock

    /// Refreshes `now` and processes any deadline that passed. Called ~10×/s while the
    /// main screen is visible and running, and on every activation/intent.
    func tick() {
        let date = Date()
        now = date
        let events = engine.advance(to: date)
        if !events.isEmpty {
            handle(events: events, at: date)
            commit()
        }
    }

    // MARK: - Commands (UI)

    func toggle() {
        mutate { engine, date in engine.toggle(at: date) }
        if engine.isRunning {
            Task { await ensurePermissions() }
        }
    }

    func reset() {
        mutate { engine, _ in engine.reset(); return [] }
    }

    func setMode(_ mode: TimerMode) {
        mutate { engine, _ in engine.setMode(mode); return [] }
    }

    func adjust(by seconds: Int) {
        mutate { engine, date in engine.adjust(by: TimeInterval(seconds), at: date) }
    }

    func applyPreset(minutes: Int) {
        mutate { engine, _ in engine.applyPreset(minutes: minutes); return [] }
    }

    func commitDigits(hours: Int, minutes: Int, seconds: Int) {
        mutate { engine, _ in engine.commitDigits(hours: hours, minutes: minutes, seconds: seconds); return [] }
    }

    func setInterval(workMinutes: Int? = nil, restMinutes: Int? = nil, cycles: Int? = nil) {
        mutate { engine, _ in
            engine.setInterval(workMinutes: workMinutes, restMinutes: restMinutes, cycles: cycles)
            return []
        }
    }

    func toggleSound() {
        mutate { engine, _ in engine.setSound(!engine.config.sound); return [] }
    }

    func toggleReverse() {
        mutate { engine, _ in engine.setReverse(!engine.config.reverse); return [] }
    }

    func requestAlarmAuthorization() async {
        alarmAuthorization = await alarms.requestAuthorization()
        scheduleSync()
    }

    // MARK: - Commands (App Intents)

    /// Entry point for `LiveActivityIntent`s (runs in the app process, possibly launched
    /// in the background). Waits for reconciliation so the work finishes before the intent returns.
    func handle(_ command: TimerCommand) async {
        if store.needsReconcile {
            engine = store.loadEngine()
            store.needsReconcile = false
        }
        alarmAuthorization = alarms.authorization
        switch command {
        case .pause:
            mutate { engine, date in engine.pause(at: date) }
        case .resume:
            mutate { engine, date in engine.start(at: date); return [] }
        case .toggle:
            mutate { engine, date in engine.toggle(at: date) }
        case .reset:
            mutate { engine, _ in engine.reset(); return [] }
        case .alarmStopped:
            tick()
            scheduleSync()
        }
        await syncChain?.value
    }

    // MARK: - Internals

    private func mutate(_ body: (inout TimerEngine, Date) -> [TimerEvent]) {
        let date = Date()
        now = date
        let events = body(&engine, date)
        handle(events: events, at: date)
        commit()
    }

    /// Foreground beep for events that just happened (not for ones caught up after a
    /// suspension — the notification/alarm already fired for those). Skipped when AlarmKit
    /// is the active backend because the system alarm rings by itself.
    private func handle(events: [TimerEvent], at date: Date) {
        guard !events.isEmpty, isAppActive, engine.config.sound, activeBackend != .alarmKit else { return }
        let isRecent = events.contains { event in
            switch event {
            case .phaseEnded(_, cycle: _, at: let at), .finished(at: let at):
                return date.timeIntervalSince(at) < 2
            }
        }
        if isRecent {
            beeper.play()
        }
    }

    private func commit() {
        store.saveEngine(engine)
        WidgetCenter.shared.reloadAllTimelines()
        scheduleSync()
    }

    private func scheduleSync() {
        let previous = syncChain
        syncChain = Task { [weak self] in
            await previous?.value
            await self?.reconcile()
        }
    }

    /// Brings AlarmKit / notifications / ActivityKit in line with the current engine state.
    private func reconcile() async {
        let date = Date()
        let current = engine
        let plan = AlertPlanner.plan(
            for: current,
            at: date,
            alarmKitAuthorized: alarmAuthorization == .authorized
        )
        activeBackend = plan.backend

        if plan.backend == .alarmKit {
            await alarms.apply(plan, engine: current)
        } else {
            alarms.cancelAll()
        }

        if plan.backend == .localNotification {
            await notifications.apply(plan)
        } else {
            await notifications.cancelAll()
        }

        switch plan.liveActivity {
        case .activityKit:
            await liveActivities.show(LiveTimerState(engine: current, at: date), staleDate: plan.liveActivityStaleDate)
        case .alarmKit, .none:
            let advanced = current.advanced(to: date)
            let finalState = advanced.isFinished ? LiveTimerState(engine: advanced, at: date) : nil
            await liveActivities.end(finalState: finalState)
        }
    }

    private func ensurePermissions() async {
        if engine.mode != .stopwatch, engine.config.sound, alarmAuthorization == .notDetermined {
            alarmAuthorization = await alarms.requestAuthorization()
        }
        if !UserDefaults.standard.bool(forKey: Self.notificationsRequestedKey) {
            UserDefaults.standard.set(true, forKey: Self.notificationsRequestedKey)
            _ = await notifications.requestAuthorization()
        }
        scheduleSync()
    }

    /// Keeps the engine in sync when the countdown alarm is paused/resumed from system UI
    /// (e.g. Apple Watch / the system alarm presentation) rather than from our intents.
    private func observeAlarmUpdates() {
        alarmObservation?.cancel()
        alarmObservation = Task { [weak self] in
            for await list in AlarmManager.shared.alarmUpdates {
                self?.alarmsChanged(list)
            }
        }
    }

    private func alarmsChanged(_ list: [Alarm]) {
        let record = store.alarmRecord
        guard let id = record.countdownID,
              let alarm = list.first(where: { $0.id == id }) else { return }
        switch alarm.state {
        case .paused where engine.isRunning && !record.paused:
            mutate { engine, date in engine.pause(at: date) }
        case .countdown where engine.isPaused && record.paused:
            mutate { engine, date in engine.start(at: date); return [] }
        default:
            break
        }
    }
}
