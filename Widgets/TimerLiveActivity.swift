import SwiftUI
import WidgetKit
import ActivityKit
import TimerCore

/// ActivityKit Live Activity: stopwatch, and countdown/interval when AlarmKit is not used.
/// Appears on the lock screen, in the Dynamic Island, and automatically in StandBy.
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VisualTimerAttributes.self) { context in
            LiveActivityLockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Palette.lcd)
                .activitySystemActionForegroundColor(Palette.dark)
        } dynamicIsland: { context in
            timerDynamicIsland(state: context.state, isStale: context.isStale)
        }
        .supplementalActivityFamilies([.small, .medium])
    }
}
