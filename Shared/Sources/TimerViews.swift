import SwiftUI
import WidgetKit
import TimerCore

/// A row of `count` equal segments separated by `gap` — used as the bar track and as a mask.
struct SegmentRow: View {
    var count: Int = TimerSnapshot.barCount
    var gap: CGFloat
    var color: Color

    var body: some View {
        HStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { _ in
                Rectangle().fill(color)
            }
        }
    }
}

/// Static 40-bar meter for a known fraction (app main screen, paused/ready widgets).
/// Each bar is partially filled exactly like the HTML `.fill` width formula.
struct BarMeter: View {
    var fraction: Double
    var reverse: Bool
    var count: Int = TimerSnapshot.barCount
    var gap: CGFloat = 3
    var fill: Color = Palette.dark
    var track: Color = Palette.track

    var body: some View {
        HStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { index in
                let amount = TimerSnapshot.barFill(fraction: fraction, index: index, count: count, reverse: reverse)
                Rectangle()
                    .fill(track)
                    .overlay {
                        Rectangle()
                            .fill(fill)
                            .scaleEffect(x: amount, y: 1, anchor: reverse ? .trailing : .leading)
                    }
                    .clipped()
            }
        }
        .widgetAccentable()
        .accessibilityElement()
        .accessibilityLabel("残量")
        .accessibilityValue("\(Int((fraction * 100).rounded()))%")
    }
}

/// System-animated 40-bar meter for widgets / Live Activities.
///
/// A WidgetKit/ActivityKit view cannot redraw every second, so the fill is a
/// `ProgressView(timerInterval:countsDown:)` (rendered and advanced by the system),
/// stretched to the bar height and masked by 40 segments. This reproduces the HTML
/// partial-bar look without sending any updates.
struct LiveBarMeter: View {
    var range: ClosedRange<Date>
    var countsDown: Bool
    var reverse: Bool
    var count: Int = TimerSnapshot.barCount
    var gap: CGFloat = 2
    var height: CGFloat = 24
    var fill: Color = Palette.dark
    var track: Color = Palette.track

    var body: some View {
        ZStack {
            SegmentRow(count: count, gap: gap, color: track)
            ProgressView(timerInterval: range, countsDown: countsDown) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(fill)
            // Linear progress views are ~4 pt tall; stretch to the bar height.
            // Mirroring flips the fill anchor for the "左から右" direction.
            .scaleEffect(x: reverse ? -1 : 1, y: height / 4, anchor: .center)
            .frame(height: height)
            .mask {
                SegmentRow(count: count, gap: gap, color: .black)
            }
            .widgetAccentable()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Chooses the live (system-ticking) or static bar for a `LiveTimerState`.
struct TimerBar: View {
    var state: LiveTimerState
    var gap: CGFloat = 2
    var height: CGFloat = 24
    var fill: Color = Palette.dark
    var track: Color = Palette.track

    var body: some View {
        if let range = state.progressRange {
            LiveBarMeter(
                range: range, countsDown: state.countsDown, reverse: state.reverse,
                gap: gap, height: height, fill: fill, track: track
            )
        } else {
            BarMeter(
                fraction: state.isFinished && state.countsDown ? 0 : state.frozenFraction,
                reverse: state.reverse, gap: gap, fill: fill, track: track
            )
            .frame(height: height)
        }
    }
}

/// LCD digits for a `LiveTimerState`: system timer text while running, static otherwise.
struct LiveTimerText: View {
    var state: LiveTimerState
    /// When the Live Activity is stale (its phase already ended and no update arrived).
    var isStale: Bool = false

    var body: some View {
        if let range = state.timerRange, !isStale {
            Text(timerInterval: range, countsDown: state.countsDown, showsHours: true)
                .monospacedDigit()
        } else if isStale && state.countsDown {
            Text("00:00:00").monospacedDigit()
        } else {
            Text(state.frozenText).monospacedDigit()
        }
    }
}

/// `0 ¼ ½ ¾ FULL` scale under the bars.
struct ScaleLabels: View {
    var body: some View {
        HStack {
            Text("0")
            Spacer()
            Text("¼")
            Spacer()
            Text("½")
            Spacer()
            Text("¾")
            Spacer()
            Text("FULL")
        }
        .font(.system(size: 11, design: .monospaced))
    }
}

extension LiveTimerState {
    /// Meta-row text, e.g. `TIMER · RUN` (HTML status line).
    var statusLine: String {
        let prefix: String
        switch mode {
        case .stopwatch: prefix = "COUNT UP"
        case .interval: prefix = phase.label
        case .countdown: prefix = "TIMER"
        }
        return prefix + " · " + statusWord
    }

    /// SF Symbol for compact presentations.
    var symbolName: String {
        switch mode {
        case .stopwatch: return "stopwatch"
        case .interval: return phase == .work ? "figure.run" : "cup.and.saucer"
        case .countdown: return "timer"
        }
    }
}
