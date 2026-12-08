#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

/// What the Dynamic Island / Lock Screen shows for Matix.
/// Shared by the app (which starts and updates it) and the widget (which draws it).
struct PracticeAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// false: just the Matix logo (the app is open but no round is running).
        var inRound: Bool
        var title: String      // e.g. "Fractions"
        var progress: Double   // 0...1 through the round
        var points: Int
        var streak: Int
        /// The last answer: "ok" (correct), "no" (incorrect) or "" (not answered yet).
        var result: String
    }
}

/// The "End" button inside the expanded Dynamic Island. Runs without opening the app.
struct EndPracticeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End practice"
    func perform() async throws -> some IntentResult {
        for activity in Activity<PracticeAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
#endif
