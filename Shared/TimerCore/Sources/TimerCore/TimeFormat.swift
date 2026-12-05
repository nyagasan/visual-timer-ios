import Foundation

public enum TimeFormat {
    /// `[HH, MM, SS]`, zero padded. Hours are not wrapped (max 99 for 359 999 s).
    /// Mirrors HTML `fmt(v)`.
    public static func components(_ seconds: Int) -> [String] {
        let v = max(0, seconds)
        return [v / 3600, (v / 60) % 60, v % 60].map { value in
            value < 10 ? "0\(value)" : "\(value)"
        }
    }

    /// `HH:MM:SS`
    public static func hms(_ seconds: Int) -> String {
        components(seconds).joined(separator: ":")
    }

    /// Countdown display rounding: HTML uses `Math.ceil(remain)`.
    /// A tiny epsilon absorbs floating-point noise from date arithmetic
    /// (e.g. 1499.9999999 should still read 25:00, 1500.0000001 should not read 25:01).
    public static func ceilSeconds(_ value: Double) -> Int {
        Int((value - 1e-6).rounded(.up)).clamped(0, TimerConfig.maxSeconds)
    }

    /// Stopwatch display rounding: HTML uses `Math.floor(elapsed)`.
    public static func floorSeconds(_ value: Double) -> Int {
        Int((value + 1e-6).rounded(.down)).clamped(0, TimerConfig.maxSeconds)
    }
}
