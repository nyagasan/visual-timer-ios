import Foundation

/// Measurement mode. Raw values match the HTML version's `cfg.mode`.
public enum TimerMode: String, Codable, CaseIterable, Hashable, Sendable {
    case countdown = "down"
    case stopwatch = "up"
    case interval

    /// Tab label (HTML: タイマー / ストップウォッチ / インターバル).
    public var tabTitle: String {
        switch self {
        case .countdown: return "タイマー"
        case .stopwatch: return "ストップウォッチ"
        case .interval: return "インターバル"
        }
    }
}

/// Interval phase. There is never a rest after the final work phase.
public enum IntervalPhase: String, Codable, Hashable, Sendable {
    case work
    case rest

    /// HTML: `phase.toUpperCase()`
    public var label: String { rawValue.uppercased() }
}

/// Persisted user settings. Mirrors the HTML `cfg` object
/// (`{mode, down, work, rest, cycles, sound, reverse}`), all durations in seconds.
public struct TimerConfig: Codable, Equatable, Hashable, Sendable {
    /// 99:59:59 — the largest value the HH:MM:SS display can show.
    public static let maxSeconds = 359_999
    /// HTML number inputs: work/rest 1…999 minutes, cycles 1…99.
    public static let maxPhaseMinutes = 999
    public static let maxCycles = 99
    /// Quick-setting presets in minutes.
    public static let presetMinutes = [1, 3, 5, 10, 15, 25, 30, 60]
    /// Adjust buttons in seconds: −1分 / ＋1分 / ＋5分 / ＋10分.
    public static let adjustSteps = [-60, 60, 300, 600]

    public var mode: TimerMode
    /// Countdown duration (seconds). Also the stopwatch bar's "FULL" scale, as in HTML.
    public var down: Int
    /// Interval work duration (seconds).
    public var work: Int
    /// Interval rest duration (seconds).
    public var rest: Int
    /// Number of work phases.
    public var cycles: Int
    /// End sound on/off.
    public var sound: Bool
    /// Bar direction. `false` = bars deplete right→left (fill anchored left), as HTML default.
    public var reverse: Bool

    public init(
        mode: TimerMode = .countdown,
        down: Int = 1500,
        work: Int = 1500,
        rest: Int = 300,
        cycles: Int = 4,
        sound: Bool = true,
        reverse: Bool = false
    ) {
        self.mode = mode
        self.down = down
        self.work = work
        self.rest = rest
        self.cycles = cycles
        self.sound = sound
        self.reverse = reverse
        sanitize()
    }

    private enum CodingKeys: String, CodingKey {
        case mode, down, work, rest, cycles, sound, reverse
    }

    /// Tolerant decoding: missing/invalid keys fall back to defaults,
    /// like `Object.assign(cfg, JSON.parse(saved))` in the HTML version.
    public init(from decoder: Decoder) throws {
        let defaults = TimerConfig()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decodeIfPresent(TimerMode.self, forKey: .mode)) ?? defaults.mode
        down = (try? c.decodeIfPresent(Int.self, forKey: .down)) ?? defaults.down
        work = (try? c.decodeIfPresent(Int.self, forKey: .work)) ?? defaults.work
        rest = (try? c.decodeIfPresent(Int.self, forKey: .rest)) ?? defaults.rest
        cycles = (try? c.decodeIfPresent(Int.self, forKey: .cycles)) ?? defaults.cycles
        sound = (try? c.decodeIfPresent(Bool.self, forKey: .sound)) ?? defaults.sound
        reverse = (try? c.decodeIfPresent(Bool.self, forKey: .reverse)) ?? defaults.reverse
        sanitize()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(mode, forKey: .mode)
        try c.encode(down, forKey: .down)
        try c.encode(work, forKey: .work)
        try c.encode(rest, forKey: .rest)
        try c.encode(cycles, forKey: .cycles)
        try c.encode(sound, forKey: .sound)
        try c.encode(reverse, forKey: .reverse)
    }

    mutating func sanitize() {
        down = down.clamped(1, Self.maxSeconds)
        work = work.clamped(1, Self.maxSeconds)
        rest = rest.clamped(1, Self.maxSeconds)
        cycles = cycles.clamped(1, Self.maxCycles)
    }

    /// Whole interval session length: work×cycles + rest×(cycles−1) (no final rest).
    public var intervalTotalSeconds: Int {
        work * cycles + rest * (cycles - 1)
    }

    /// HTML summary line: `合計 HH:MM:SS（最終休憩なし）`.
    public var intervalSummary: String {
        "合計 " + TimeFormat.hms(intervalTotalSeconds) + "（最終休憩なし）"
    }

    /// Bar direction button label (HTML: reverse ? '左から右 →' : '右から左 ←').
    public var directionLabel: String {
        reverse ? "左から右 →" : "右から左 ←"
    }
}

extension Comparable {
    func clamped(_ lower: Self, _ upper: Self) -> Self {
        Swift.max(lower, Swift.min(upper, self))
    }
}
