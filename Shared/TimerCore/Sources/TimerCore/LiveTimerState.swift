import Foundation

/// Minimal, date-based state for Live Activities and widgets.
///
/// Used directly as `VisualTimerAttributes.ContentState` (ActivityKit) and built from
/// AlarmKit's presentation state for the AlarmKit Live Activity, so both render with the
/// same views. Contains only dates + a handful of scalars — well under the 4 KB
/// ActivityKit payload limit (see `LiveTimerStateTests`). The views tick via
/// `Text(timerInterval:)` / `ProgressView(timerInterval:)`; no per-second updates are sent.
public struct LiveTimerState: Codable, Hashable, Sendable {
    public var mode: TimerMode
    public var phase: IntervalPhase
    public var cycle: Int
    public var cycles: Int
    /// Current phase total (stopwatch: bar FULL scale).
    public var phaseTotal: Double
    /// Running countdown/interval: current phase deadline.
    public var phaseEnd: Date?
    /// Running stopwatch: virtual start.
    public var stopwatchStart: Date?
    /// Remaining (countdown/interval) or elapsed (stopwatch) seconds at capture time;
    /// what is shown when not running.
    public var frozenSeconds: Double
    public var status: DisplayStatus
    public var reverse: Bool
    /// Whether another phase follows the current one (interval only).
    public var hasNextPhase: Bool

    public init(
        mode: TimerMode,
        phase: IntervalPhase,
        cycle: Int,
        cycles: Int,
        phaseTotal: Double,
        phaseEnd: Date?,
        stopwatchStart: Date?,
        frozenSeconds: Double,
        status: DisplayStatus,
        reverse: Bool,
        hasNextPhase: Bool
    ) {
        self.mode = mode
        self.phase = phase
        self.cycle = cycle
        self.cycles = cycles
        self.phaseTotal = max(1, phaseTotal)
        self.phaseEnd = phaseEnd
        self.stopwatchStart = stopwatchStart
        self.frozenSeconds = frozenSeconds
        self.status = status
        self.reverse = reverse
        self.hasNextPhase = hasNextPhase
    }

    /// Captures the engine at `now` (phases advanced on a copy).
    public init(engine: TimerEngine, at now: Date) {
        let e = engine.advanced(to: now)
        let snap = TimerSnapshot(engine: e, at: now)
        self.init(
            mode: e.mode,
            phase: e.phase,
            cycle: e.cycle,
            cycles: e.plan.cycles,
            phaseTotal: e.mode == .stopwatch ? Double(e.config.down) : e.total,
            phaseEnd: snap.phaseEndDate,
            stopwatchStart: snap.stopwatchStartDate,
            frozenSeconds: e.mode == .stopwatch ? snap.elapsed : snap.remaining,
            status: snap.status,
            reverse: e.config.reverse,
            hasNextPhase: e.mode == .interval && (e.phase == .rest || e.cycle < e.plan.cycles)
        )
    }

    public var isRunning: Bool { status == .running }
    public var isFinished: Bool { status == .finished }
    /// Countdown/interval count down; stopwatch counts up.
    public var countsDown: Bool { mode != .stopwatch }

    /// Range for `Text(timerInterval:countsDown:)` while running.
    public var timerRange: ClosedRange<Date>? {
        guard isRunning else { return nil }
        if let end = phaseEnd {
            return end.addingTimeInterval(-phaseTotal)...end
        }
        if let start = stopwatchStart {
            return start...start.addingTimeInterval(TimeInterval(TimerConfig.maxSeconds))
        }
        return nil
    }

    /// Range for `ProgressView(timerInterval:countsDown:)` while running.
    /// Countdown: empties over the phase. Stopwatch: fills over `config.down` (HTML quirk).
    public var progressRange: ClosedRange<Date>? {
        guard isRunning else { return nil }
        if let end = phaseEnd {
            return end.addingTimeInterval(-phaseTotal)...end
        }
        if let start = stopwatchStart {
            return start...start.addingTimeInterval(phaseTotal)
        }
        return nil
    }

    /// Bar ratio when not running.
    public var frozenFraction: Double {
        (frozenSeconds / phaseTotal).clamped(0, 1)
    }

    /// `HH:MM:SS` when not running.
    public var frozenText: String {
        TimeFormat.hms(countsDown ? TimeFormat.ceilSeconds(frozenSeconds) : TimeFormat.floorSeconds(frozenSeconds))
    }

    /// `WORK 2/4`, `STOPWATCH`, `COUNTDOWN`.
    public var phaseLabel: String {
        switch mode {
        case .interval: return "\(phase.label) \(cycle)/\(cycles)"
        case .stopwatch: return "STOPWATCH"
        case .countdown: return "COUNTDOWN"
        }
    }

    /// Short status for compact UIs.
    public var statusWord: String { status.rawValue }

    /// Label of the phase that follows, e.g. `REST 2/4`.
    public var nextPhaseLabel: String? {
        guard hasNextPhase else { return nil }
        if phase == .work { return "REST \(cycle)/\(cycles)" }
        return "WORK \(cycle + 1)/\(cycles)"
    }
}
