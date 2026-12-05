import SwiftUI
import WidgetKit

@main
struct VisualTimerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TimerWidget()
        TimerLiveActivity()
        AlarmLiveActivity()
    }
}
