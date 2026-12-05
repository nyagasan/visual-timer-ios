import Foundation
import ActivityKit
import TimerCore

/// Owns the ActivityKit Live Activity (`VisualTimerAttributes`) used for the stopwatch and
/// for the countdown/interval fallback. Updates are sent only on state changes
/// (start/pause/resume/adjust/phase change) — never per second.
@MainActor
final class LiveActivityController {

    var isEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func show(_ state: LiveTimerState, staleDate: Date?) async {
        guard isEnabled else { return }
        let content = ActivityContent(state: state, staleDate: staleDate, relevanceScore: 100)
        let activities = Activity<VisualTimerAttributes>.activities
        if let current = activities.first {
            await current.update(content)
            for extra in activities.dropFirst() {
                await extra.end(nil, dismissalPolicy: .immediate)
            }
        } else {
            do {
                _ = try Activity.request(attributes: VisualTimerAttributes(), content: content, pushType: nil)
            } catch {
                // Not in foreground / disabled / over the system limit: alerts still work.
            }
        }
    }

    /// Ends all activities. With a final state (finished), the END state stays on the
    /// lock screen for a few minutes; otherwise it disappears immediately.
    func end(finalState: LiveTimerState?) async {
        for activity in Activity<VisualTimerAttributes>.activities {
            if let finalState {
                let content = ActivityContent(state: finalState, staleDate: nil)
                await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(5 * 60)))
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
