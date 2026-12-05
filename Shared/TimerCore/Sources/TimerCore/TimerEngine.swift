import Foundation

/// Something that happened while advancing the clock. The app uses these to
/// beep in the foreground and to re-plan alarms/notifications.
public enum TimerEvent: Equatable, Sendable {
    /// A non-final interval phase ended (the next phase started at the same instant).
    case phaseEnded(IntervalPhase, cycle: Int, at: Date)
    /// The countdown / last interval work phase / stopwatch maximum was reached.
    case finished(at: Date)
}

/// Snapshot of the interval settings taken at reset, so changing settings can
/// never corrupt a running session.
public struct IntervalPlan: Codable, Equatable, Hashable, Sendable {
    public var work: Int
    public var rest: Int
    public var cycles: Int

    public init(work: Int, rest: Int, cycles: Int) {
        self.work = work
        self.rest = rest
        self.cycles = cycles
    }

    init(_ config: TimerConfig) {
        self.init(work: config.work, rest: config.rest, cycles: config.cycles)
    }
}

/// One phase on the future timeline of a running countdown/interval.
public struct PhaseSegment: Equatable, Sendable {
    public var phase: IntervalPhase
    public var cycle: Int
    /// Virtual start (`end − duration`); for the current phase this may be in the past.
    public var start: Date
    public var end: Date
    public var isFinal: Bool

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// The single source of truth for the timer.
///
/// Pure value type: every operation takes `now` explicitly, nothing reads the clock.
/// Remaining/elapsed time is never accumulated by a ticking loop — it is always
/// derived from `endDate` / `startDate` / `pausedAt` (deadline-based, drift-free,
/// same approach as the HTML version's `deadline`).
///
/// State encoding:
/// - ready:    `startDate == nil && endDate == nil`
/// - running:  a date is set, `pausedAt == nil`, `finishedAt == nil`
/// - paused:   a date is set, `pausedAt != nil`
/// - finished: `finishedAt != nil`
public struct TimerEngine: Codable, Equatable, Sendable {
    public private(set) var config: TimerConfig
    public private(set) var phase: IntervalPhase
    /// 1-based work cycle.
    public private(set) var cycle: Int
    /// Duration of the current phase in seconds (HTML `total`). Can differ from the
    /// configured value after ±adjustments while running.
    public private(set) var total: TimeInterval
    public private(set) var plan: IntervalPlan
    /// Stopwatch: virtual start (now − elapsed).
    public private(set) var startDate: Date?
    /// Countdown/interval: deadline of the current phase.
    public private(set) var endDate: Date?
    public private(set) var pausedAt: Date?
    public private(set) var finishedAt: Date?
    /// Bumped whenever the deadline is re-based for a reason other than pause/resume
    /// (start from ready, reset, ±adjust). Used to tell "same alarm, just paused"
    /// apart from "alarms must be rebuilt".
    public private(set) var revision: Int

    public init(config: TimerConfig = TimerConfig()) {
        self.config = config
        self.phase = .work
        self.cycle = 1
        self.total = 0
        self.plan = IntervalPlan(config)
        self.startDate = nil
        self.endDate = nil
        self.pausedAt = nil
        self.finishedAt = nil
        self.revision = 0
        reset()
    }

    // MARK: - State queries

    public var mode: TimerMode { config.mode }
    public var hasStarted: Bool { startDate != nil || endDate != nil }
    public var isFinished: Bool { finishedAt != nil }
    public var isRunning: Bool { hasStarted && pausedAt == nil && !isFinished }
    public var isPaused: Bool { hasStarted && pausedAt != nil && !isFinished }

    /// Opaque identity of the current scheduled deadline, stable across pause/resume.
    public var scheduleToken: String { "\(revision)-\(phase.rawValue)-\(cycle)" }

    /// Stopwatch auto-stop date (99:59:59 after the virtual start).
    public var stopwatchLimitDate: Date? {
        guard mode == .stopwatch, let start = startDate else { return nil }
        return start.addingTimeInterval(TimeInterval(TimerConfig.maxSeconds))
    }

    /// Remaining seconds of the current phase, *without* advancing phases.
    /// Prefer `snapshot(at:)` / `advanced(to:)` for display.
    func rawRemaining(at now: Date) -> TimeInterval {
        if isFinished { return 0 }
        guard let end = endDate else { return total }
        return max(0, end.timeIntervalSince(pausedAt ?? now))
    }

    /// Stopwatch elapsed seconds, *without* applying the max-time stop.
    func rawElapsed(at now: Date) -> TimeInterval {
        if isFinished { return TimeInterval(TimerConfig.maxSeconds) }
        guard let start = startDate else { return 0 }
        return min(TimeInterval(TimerConfig.maxSeconds), max(0, (pausedAt ?? now).timeIntervalSince(start)))
    }

    /// Remaining time in the current phase after advancing to `now`.
    public func remaining(at now: Date) -> TimeInterval {
        advanced(to: now).rawRemaining(at: now)
    }

    /// Stopwatch elapsed time after advancing to `now`.
    public func elapsed(at now: Date) -> TimeInterval {
        advanced(to: now).rawElapsed(at: now)
    }

    /// Non-mutating `advance(to:)`.
    public func advanced(to now: Date) -> TimerEngine {
        var copy = self
        _ = copy.advance(to: now)
        return copy
    }

    /// Whether the HH:MM:SS fields may be edited (HTML: disabled when running || up || rest).
    public var canEditDigits: Bool {
        !isRunning && mode != .stopwatch && phase != .rest
    }

    // MARK: - Clock

    /// Processes every deadline that has passed by `now` (possibly several, e.g. after
    /// the app was suspended), exactly like the HTML `while (running && remain === 0)` loop.
    /// Phase boundaries are chained from the previous deadline, not from `now`,
    /// so there is no drift.
    @discardableResult
    public mutating func advance(to now: Date) -> [TimerEvent] {
        guard isRunning else { return [] }
        var events: [TimerEvent] = []
        switch mode {
        case .stopwatch:
            if let limit = stopwatchLimitDate, now >= limit {
                finishedAt = limit
                events.append(.finished(at: limit))
            }
        case .countdown, .interval:
            while isRunning, let end = endDate, end <= now {
                if mode == .interval && (phase == .rest || cycle < plan.cycles) {
                    events.append(.phaseEnded(phase, cycle: cycle, at: end))
                    if phase == .work {
                        phase = .rest
                        total = TimeInterval(plan.rest)
                    } else {
                        phase = .work
                        cycle += 1
                        total = TimeInterval(plan.work)
                    }
                    endDate = end.addingTimeInterval(total)
                } else {
                    finishedAt = end
                    events.append(.finished(at: end))
                }
            }
        }
        return events
    }

    // MARK: - Commands

    /// HTML `start()`: pause if running, otherwise start/resume (restarting if finished).
    @discardableResult
    public mutating func toggle(at now: Date) -> [TimerEvent] {
        if isRunning {
            return pause(at: now)
        }
        start(at: now)
        return []
    }

    /// Starts from ready, resumes from paused, or restarts after finishing.
    public mutating func start(at now: Date) {
        guard !isRunning else { return }
        if isFinished { reset() }
        if let paused = pausedAt {
            let shift = now.timeIntervalSince(paused)
            startDate = startDate?.addingTimeInterval(shift)
            endDate = endDate?.addingTimeInterval(shift)
            pausedAt = nil
        } else {
            if mode == .stopwatch {
                startDate = now
            } else {
                endDate = now.addingTimeInterval(total)
            }
            revision += 1
        }
    }

    /// Pauses (after first processing any deadline that already passed).
    @discardableResult
    public mutating func pause(at now: Date) -> [TimerEvent] {
        let events = advance(to: now)
        if isRunning {
            pausedAt = now
        }
        return events
    }

    /// HTML `reset()`: back to READY with the configured duration, work phase, cycle 1.
    public mutating func reset() {
        phase = .work
        cycle = 1
        plan = IntervalPlan(config)
        total = TimeInterval(mode == .interval ? config.work : config.down)
        startDate = nil
        endDate = nil
        pausedAt = nil
        finishedAt = nil
        revision += 1
    }

    /// HTML `setTime(t)`: sets the countdown (or interval work) duration and resets.
    /// Ignored while running.
    public mutating func setTime(_ seconds: TimeInterval) {
        guard !isRunning else { return }
        let value = Int(seconds.rounded()).clamped(1, TimerConfig.maxSeconds)
        if mode == .interval {
            config.work = value
        } else {
            config.down = value
        }
        reset()
    }

    /// Quick preset (minutes).
    public mutating func applyPreset(minutes: Int) {
        setTime(TimeInterval(minutes * 60))
    }

    /// Commit of the editable HH:MM:SS fields (minutes/seconds capped at 59 as in HTML).
    public mutating func commitDigits(hours: Int, minutes: Int, seconds: Int) {
        let h = max(0, hours)
        let m = min(59, max(0, minutes))
        let s = min(59, max(0, seconds))
        setTime(TimeInterval(h * 3600 + m * 60 + s))
    }

    /// −1/＋1/＋5/＋10 分. While running, extends/shortens the *current* phase
    /// (remaining clamped to ≥1 s, total grows to keep the bar consistent);
    /// otherwise changes the configured duration (HTML semantics).
    @discardableResult
    public mutating func adjust(by delta: TimeInterval, at now: Date) -> [TimerEvent] {
        guard mode != .stopwatch else { return [] }
        if isRunning {
            let events = advance(to: now)
            guard isRunning else { return events }
            let remain = (rawRemaining(at: now) + delta).clamped(1, TimeInterval(TimerConfig.maxSeconds))
            total = max(remain, total + delta)
            endDate = now.addingTimeInterval(remain)
            revision += 1
            return events
        }
        setTime((isFinished ? total : rawRemaining(at: now)) + delta)
        return []
    }

    /// Mode tab. Ignored while running (tabs are disabled in HTML).
    public mutating func setMode(_ mode: TimerMode) {
        guard !isRunning else { return }
        config.mode = mode
        reset()
    }

    /// Interval settings (minutes / count). Each argument is optional; resets the timer.
    public mutating func setInterval(workMinutes: Int? = nil, restMinutes: Int? = nil, cycles: Int? = nil) {
        guard !isRunning else { return }
        if let w = workMinutes { config.work = w.clamped(1, TimerConfig.maxPhaseMinutes) * 60 }
        if let r = restMinutes { config.rest = r.clamped(1, TimerConfig.maxPhaseMinutes) * 60 }
        if let c = cycles { config.cycles = c.clamped(1, TimerConfig.maxCycles) }
        reset()
    }

    /// End sound on/off (does not reset).
    public mutating func setSound(_ on: Bool) {
        config.sound = on
    }

    /// Bar direction (does not reset).
    public mutating func setReverse(_ reverse: Bool) {
        config.reverse = reverse
    }

    // MARK: - Future timeline

    /// The current and all future phases of a *running* countdown/interval, as seen at `now`.
    /// Empty when ready, paused, finished or in stopwatch mode.
    public func remainingSegments(at now: Date) -> [PhaseSegment] {
        let e = advanced(to: now)
        guard e.isRunning, e.mode != .stopwatch, let firstEnd = e.endDate else { return [] }
        var segments: [PhaseSegment] = []
        var phase = e.phase
        var cycle = e.cycle
        var start = firstEnd.addingTimeInterval(-e.total)
        var end = firstEnd
        while true {
            let isFinal = !(e.mode == .interval && (phase == .rest || cycle < e.plan.cycles))
            segments.append(PhaseSegment(phase: phase, cycle: cycle, start: start, end: end, isFinal: isFinal))
            if isFinal { break }
            let duration: TimeInterval
            if phase == .work {
                phase = .rest
                duration = TimeInterval(e.plan.rest)
            } else {
                phase = .work
                cycle += 1
                duration = TimeInterval(e.plan.work)
            }
            start = end
            end = end.addingTimeInterval(duration)
        }
        return segments
    }

    /// Future instants at which the displayed state changes discretely (phase
    /// boundaries, finish, stopwatch limit). Used for WidgetKit timeline entries;
    /// the seconds in between are rendered by `Text(timerInterval:)`.
    public func timelineDates(after now: Date, limit: Int = 40) -> [Date] {
        let e = advanced(to: now)
        guard e.isRunning else { return [] }
        if e.mode == .stopwatch {
            return e.stopwatchLimitDate.map { [$0] } ?? []
        }
        return Array(e.remainingSegments(at: now).map(\.end).filter { $0 > now }.prefix(limit))
    }
}
