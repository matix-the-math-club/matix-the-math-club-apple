import Foundation
#if os(iOS)
import ActivityKit
#endif

/// Starts, updates and ends the Dynamic Island activity from the page's `live` messages.
/// On the Mac (no Dynamic Island) every call does nothing.
@MainActor
enum LivePractice {
    static func update(title: String, progress: Double, points: Int, streak: Int) {
        #if os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = PracticeAttributes.ContentState(progress: min(max(progress, 0), 1), points: points, streak: streak)
        let content = ActivityContent(state: state, staleDate: Date(timeIntervalSinceNow: 10 * 60))
        if let running = Activity<PracticeAttributes>.activities.first, running.attributes.title == title {
            Task { await running.update(content) }
        } else {
            end()
            _ = try? Activity.request(attributes: PracticeAttributes(title: title), content: content)
        }
        #endif
    }

    static func end() {
        #if os(iOS)
        for activity in Activity<PracticeAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}
