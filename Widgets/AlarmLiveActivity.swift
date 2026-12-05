import SwiftUI
import WidgetKit
import ActivityKit
import AlarmKit
import TimerCore

/// Custom UI for the Live Activity that AlarmKit creates for our countdown alarms
/// (countdown / interval when AlarmKit is authorised). AlarmKit drives the state
/// (countdown → paused → alert); we render it with the same LCD + 40-bar views.
struct AlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<VisualTimerAlarmMetadata>.self) { context in
            LiveActivityLockScreenView(
                state: LiveTimerState(alarmState: context.state, metadata: context.attributes.metadata),
                isStale: false,
                alarmID: context.state.alarmID
            )
            .activityBackgroundTint(Palette.lcd)
            .activitySystemActionForegroundColor(Palette.dark)
        } dynamicIsland: { context in
            let state = LiveTimerState(alarmState: context.state, metadata: context.attributes.metadata)
            return timerDynamicIsland(state: state, isStale: false, alarmID: context.state.alarmID)
        }
        .supplementalActivityFamilies([.small, .medium])
    }
}
