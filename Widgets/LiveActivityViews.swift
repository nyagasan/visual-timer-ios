import SwiftUI
import WidgetKit
import ActivityKit
import TimerCore

/// Pause / resume / reset (and stop for a ringing AlarmKit alarm) buttons.
/// All actions are `LiveActivityIntent`s executed in the app process.
struct LiveActivityControls: View {
    let state: LiveTimerState
    /// Set for AlarmKit activities so the alert state can offer a stop button.
    var alarmID: UUID?
    var tint: Color = Palette.dark
    var foreground: Color = .white

    var body: some View {
        HStack(spacing: 8) {
            if state.isRunning {
                Button(intent: PauseTimerIntent()) { icon("pause.fill") }
                    .accessibilityLabel("一時停止")
            } else if state.status == .paused || state.status == .ready {
                Button(intent: ResumeTimerIntent()) { icon("play.fill") }
                    .accessibilityLabel("再開")
            }
            if state.isFinished, let alarmID {
                Button(intent: AlarmStoppedIntent(alarmID: alarmID)) { icon("stop.fill") }
                    .accessibilityLabel("停止")
            } else if !state.isFinished {
                Button(intent: ResetTimerIntent()) { icon("arrow.counterclockwise") }
                    .accessibilityLabel("リセット")
            }
        }
        .buttonStyle(.plain)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 38, height: 38)
            .background(Circle().fill(tint))
    }
}

/// Lock screen / StandBy / banner presentation: LCD look with digits and the 40-bar meter.
struct LiveActivityLockScreenView: View {
    let state: LiveTimerState
    var isStale: Bool = false
    var alarmID: UUID?

    @Environment(\.activityFamily) private var activityFamily

    var body: some View {
        if activityFamily == .small {
            compact
        } else {
            full
        }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(statusLine)
                Spacer()
                Text(state.phaseLabel)
            }
            .font(.system(size: 12, design: .monospaced))
            .tracking(1)

            HStack(alignment: .center, spacing: 8) {
                LiveTimerText(state: state, isStale: isStale)
                    .font(.system(size: 44, weight: .regular, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                LiveActivityControls(state: state, alarmID: alarmID)
            }

            TimerBar(state: state, gap: 2, height: 22)

            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(16)
        .foregroundStyle(Palette.dark)
    }

    /// Apple Watch Smart Stack / CarPlay (`.small` activity family).
    private var compact: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(state.phaseLabel)
                .font(.system(size: 11, design: .monospaced))
            LiveTimerText(state: state, isStale: isStale)
                .font(.system(size: 24, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            TimerBar(state: state, gap: 1, height: 10, fill: Palette.lcd, track: Palette.lcd.opacity(0.2))
        }
        .padding(8)
        .foregroundStyle(Palette.lcd)
    }

    private var statusLine: String {
        guard isStale, state.countsDown else { return state.statusLine }
        // The phase ended without an update reaching the activity (fallback path).
        return state.hasNextPhase ? state.phase.label + " · NEXT" : "TIMER · END"
    }

    private var footer: String? {
        if isStale, let next = state.nextPhaseLabel {
            return "→ \(next) に進みました · タップして更新"
        }
        if state.isRunning, let next = state.nextPhaseLabel {
            return "次: \(next)"
        }
        return nil
    }
}

/// Dynamic Island presentation shared by the ActivityKit and AlarmKit Live Activities.
func timerDynamicIsland(state: LiveTimerState, isStale: Bool, alarmID: UUID? = nil) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            Label {
                Text(state.phaseLabel)
            } icon: {
                Image(systemName: state.symbolName)
            }
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Palette.lcd)
        }
        DynamicIslandExpandedRegion(.trailing) {
            Text(isStale && state.countsDown ? "END" : state.statusWord)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Palette.lcd)
        }
        DynamicIslandExpandedRegion(.center) {
            LiveTimerText(state: state, isStale: isStale)
                .font(.system(size: 34, weight: .regular, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
        }
        DynamicIslandExpandedRegion(.bottom) {
            VStack(spacing: 10) {
                TimerBar(state: state, gap: 1.5, height: 16, fill: Palette.lcd, track: Palette.lcd.opacity(0.18))
                LiveActivityControls(state: state, alarmID: alarmID, tint: Palette.lcd, foreground: Palette.dark)
            }
        }
    } compactLeading: {
        Image(systemName: state.symbolName)
            .foregroundStyle(Palette.lcd)
    } compactTrailing: {
        LiveTimerText(state: state, isStale: isStale)
            .font(.system(size: 14, design: .monospaced))
            .frame(width: 66)
            .foregroundStyle(Palette.lcd)
    } minimal: {
        if let range = state.progressRange {
            ProgressView(timerInterval: range, countsDown: state.countsDown) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.circular)
            .tint(Palette.lcd)
        } else {
            Image(systemName: state.symbolName)
                .foregroundStyle(Palette.lcd)
        }
    }
    .keylineTint(Palette.lcd)
}
