import Foundation

/// The LCD status word (HTML: END / RUN / READY / PAUSE).
public enum DisplayStatus: String, Codable, Hashable, Sendable {
    case ready = "READY"
    case running = "RUN"
    case paused = "PAUSE"
    case finished = "END"
}

/// Everything the main screen needs to draw one frame, derived from the engine
/// at a given instant. Pure function of (engine, now).
public struct TimerSnapshot: Equatable, Sendable {
    public let date: Date
    public let mode: TimerMode
    public let phase: IntervalPhase
    public let cycle: Int
    public let cycles: Int
    /// Current phase total (seconds). For the stopwatch this is `config.down` (HTML quirk kept:
    /// the stopwatch bar fills up over the countdown duration).
    public let total: Double
    public let remaining: Double
    public let elapsed: Double
    /// Value shown on the LCD: floor(elapsed) for the stopwatch, ceil(remaining) otherwise.
    public let displaySeconds: Int
    /// Bar/percent ratio 0…1.
    public let fraction: Double
    public let status: DisplayStatus
    public let isRunning: Bool
    public let isFinished: Bool
    public let isEditable: Bool
    public let reverse: Bool
    public let sound: Bool
    /// Running countdown/interval: deadline of the current phase.
    public let phaseEndDate: Date?
    /// Running stopwatch: virtual start.
    public let stopwatchStartDate: Date?

    public static let barCount = 40

    init(engine e: TimerEngine, at now: Date) {
        let up = e.mode == .stopwatch
        date = now
        mode = e.mode
        phase = e.phase
        cycle = e.cycle
        cycles = e.plan.cycles
        total = e.total
        remaining = e.rawRemaining(at: now)
        elapsed = e.rawElapsed(at: now)
        displaySeconds = up ? TimeFormat.floorSeconds(elapsed) : TimeFormat.ceilSeconds(remaining)
        let denominator = e.total > 0 ? e.total : 1
        fraction = ((up ? elapsed : remaining) / denominator).clamped(0, 1)
        isRunning = e.isRunning
        isFinished = e.isFinished
        isEditable = e.canEditDigits
        reverse = e.config.reverse
        sound = e.config.sound
        phaseEndDate = (e.isRunning && !up) ? e.endDate : nil
        stopwatchStartDate = (e.isRunning && up) ? e.startDate : nil

        let atStart = Double(displaySeconds) == (up ? 0 : e.total)
        if e.isFinished {
            status = .finished
        } else if e.isRunning {
            status = .running
        } else if atStart {
            status = .ready
        } else {
            status = .paused
        }
    }

    /// `[HH, MM, SS]`
    public var digits: [String] { TimeFormat.components(displaySeconds) }
    public var timeText: String { TimeFormat.hms(displaySeconds) }

    /// HTML: `Math.round(r*100) + '%'`
    public var percent: Int { Int((fraction * 100).rounded()) }

    /// Left part of the meta row, e.g. `TIMER · RUN`, `WORK · PAUSE`, `COUNT UP · READY`.
    public var statusText: String {
        let prefix: String
        switch mode {
        case .stopwatch: prefix = "COUNT UP"
        case .interval: prefix = phase.label
        case .countdown: prefix = "TIMER"
        }
        return prefix + " · " + status.rawValue
    }

    /// Brand-row label: `WORK 1/4`, `STOPWATCH`, `COUNTDOWN`.
    public var phaseLabel: String {
        switch mode {
        case .interval: return "\(phase.label) \(cycle)/\(cycles)"
        case .stopwatch: return "STOPWATCH"
        case .countdown: return "COUNTDOWN"
        }
    }

    /// Primary button title.
    public var primaryButtonTitle: String {
        if isRunning { return "Ⅱ 一時停止" }
        if isFinished { return "▶ もう一度" }
        if status == .paused { return "▶ 再開" }
        return "▶ スタート"
    }

    /// Hint line under the device.
    public var hint: String {
        if isRunning { return "計測中" }
        if mode == .stopwatch { return "経過時間を計測" }
        if isFinished { return "計測終了" }
        return "数字をタップして時間を編集"
    }

    /// Fill (0…1) of bar `index` (0 = leftmost). HTML:
    /// `clamp((r*40 - (reverse ? 39-i : i)), 0, 1)`; fill anchored left, or right when reversed.
    public static func barFill(fraction: Double, index: Int, count: Int = barCount, reverse: Bool) -> Double {
        let position = reverse ? (count - 1 - index) : index
        return (fraction * Double(count) - Double(position)).clamped(0, 1)
    }

    public func barFill(index: Int, count: Int = barCount) -> Double {
        Self.barFill(fraction: fraction, index: index, count: count, reverse: reverse)
    }
}

extension TimerEngine {
    /// Display model at `now` (advances phases on a copy; `self` is untouched).
    public func snapshot(at now: Date) -> TimerSnapshot {
        TimerSnapshot(engine: advanced(to: now), at: now)
    }
}
