import Foundation
#if os(iOS)
import ActivityKit
#endif

/// Starts, updates and ends the Dynamic Island activity from the page's `live` messages.
/// On the Mac (no Dynamic Island) every call does nothing.
@MainActor
enum LivePractice {
    /// A Math Learn round is running.
    static func update(title: String, progress: Double, points: Int, streak: Int, result: String) {
        #if os(iOS)
        show(.init(inRound: true, title: title, progress: min(max(progress, 0), 1),
                   points: points, streak: streak, result: result))
        #endif
    }

    /// Matix is open but no round is running: the island shows the Matix logo.
    static func idle() {
        #if os(iOS)
        show(.init(inRound: false, title: "Matix", progress: 0, points: 0, streak: 0, result: ""))
        #endif
    }

    static func end() {
        #if os(iOS)
        for activity in Activity<PracticeAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    #if os(iOS)
    private static func show(_ state: PracticeAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: nil)
        if let running = Activity<PracticeAttributes>.activities.first {
            Task { await running.update(content) }
        } else {
            _ = try? Activity.request(attributes: PracticeAttributes(), content: content)
        }
    }
    #endif
}
