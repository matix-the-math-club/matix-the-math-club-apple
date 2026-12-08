import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct MatixWidgets: WidgetBundle {
    var body: some Widget { PracticeLiveActivity() }
}

private let matixOrange = Color(red: 1.0, green: 0.55, blue: 0.1)

/// The Math Learn round in the Dynamic Island and on the Lock Screen.
struct PracticeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PracticeAttributes.self) { context in
            // Lock Screen / banner
            HStack(spacing: 14) {
                Ring(progress: context.state.progress).frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    Stats(state: context.state)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(.black.opacity(0.55))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "matix://open/learn"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Ring(progress: context.state.progress).frame(width: 44, height: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.attributes.title).font(.headline).lineLimit(1)
                        Stats(state: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(Int(context.state.progress * 100))%").font(.title3.bold().monospacedDigit()).foregroundStyle(matixOrange)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        // Tapping "Continue" opens the app on the round; "End" stops it without opening the app.
                        Link(destination: URL(string: "matix://open/learn")!) {
                            Label("Continue", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).tint(matixOrange)
                        Button(intent: EndPracticeIntent()) {
                            Label("End", systemImage: "xmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).tint(.white)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            } compactLeading: {
                Ring(progress: context.state.progress, line: 3).frame(width: 20, height: 20)
            } compactTrailing: {
                Text("🔥\(context.state.streak)").font(.caption.bold().monospacedDigit())
            } minimal: {
                Ring(progress: context.state.progress, line: 3).frame(width: 20, height: 20)
            }
            .keylineTint(matixOrange)
            .widgetURL(URL(string: "matix://open/learn"))
        }
    }
}

private struct Stats: View {
    let state: PracticeAttributes.ContentState
    var body: some View {
        HStack(spacing: 10) {
            Label("\(state.points)", systemImage: "star.fill").foregroundStyle(.yellow)
            Label("\(state.streak)", systemImage: "flame.fill").foregroundStyle(matixOrange)
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .labelStyle(.titleAndIcon)
    }
}

private struct Ring: View {
    let progress: Double
    var line: CGFloat = 5
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: line)
            Circle().trim(from: 0, to: max(progress, 0.02))
                .stroke(matixOrange, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
