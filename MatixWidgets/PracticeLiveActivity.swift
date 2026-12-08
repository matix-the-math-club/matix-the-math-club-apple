import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct MatixWidgets: WidgetBundle {
    var body: some Widget { PracticeLiveActivity() }
}

private let matixOrange = Color(red: 0.976, green: 0.451, blue: 0.086)
private let openURL = URL(string: "matix://open/learn")!
private typealias RoundState = PracticeAttributes.ContentState

/// Matix in the Dynamic Island and on the Lock Screen:
/// the logo while the app is open, and the round (with correct / incorrect) during Math Learn.
struct PracticeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PracticeAttributes.self) { context in
            // Lock Screen / banner
            HStack(spacing: 14) {
                if context.state.inRound {
                    Ring(progress: context.state.progress).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Stats(state: context.state)
                    }
                    Spacer(minLength: 0)
                    ResultBadge(result: context.state.result, size: 34)
                } else {
                    Logo(size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Matix").font(.headline)
                        Text("Ready to math").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .activityBackgroundTint(.black.opacity(0.55))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(openURL)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if s.inRound { Ring(progress: s.progress).frame(width: 44, height: 44) } else { Logo(size: 44) }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(s.title).font(.headline).lineLimit(1)
                        if s.inRound { Stats(state: s) } else { Text("Ready to math").font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.inRound {
                        if s.result.isEmpty {
                            Text("\(Int(s.progress * 100))%").font(.title3.bold().monospacedDigit()).foregroundStyle(matixOrange)
                        } else {
                            ResultBadge(result: s.result, size: 34)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if s.inRound {
                        VStack(spacing: 8) {
                            if !s.result.isEmpty {
                                Text(s.result == "ok" ? "Correct!" : "Incorrect")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(s.result == "ok" ? Color.green : Color.red)
                            }
                            HStack(spacing: 10) {
                                // "Continue" opens the app on the round; "End" stops it without opening the app.
                                Link(destination: openURL) {
                                    Label("Continue", systemImage: "play.fill").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent).tint(matixOrange)
                                Button(intent: EndPracticeIntent()) {
                                    Label("End", systemImage: "xmark").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered).tint(.white)
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Link(destination: openURL) {
                            Label("Open Matix", systemImage: "arrow.up.forward.app.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).tint(matixOrange)
                        .font(.subheadline.weight(.semibold))
                    }
                }
            } compactLeading: {
                if s.inRound { Ring(progress: s.progress, line: 3).frame(width: 20, height: 20) } else { Logo(size: 22) }
            } compactTrailing: {
                if !s.inRound {
                    Text("MATIX").font(.caption2.weight(.heavy)).foregroundStyle(matixOrange)
                } else if s.result.isEmpty {
                    Text("🔥\(s.streak)").font(.caption.bold().monospacedDigit())
                } else {
                    ResultBadge(result: s.result, size: 20)
                }
            } minimal: {
                if s.inRound && !s.result.isEmpty { ResultBadge(result: s.result, size: 20) }
                else if s.inRound { Ring(progress: s.progress, line: 3).frame(width: 20, height: 20) }
                else { Logo(size: 22) }
            }
            .keylineTint(s.result == "ok" ? .green : s.result == "no" ? .red : matixOrange)
            .widgetURL(openURL)
        }
    }
}

/// The Matix logo tile.
private struct Logo: View {
    let size: CGFloat
    var body: some View {
        Image("Logo").resizable().scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// Green tick for a correct answer, red cross for an incorrect one.
private struct ResultBadge: View {
    let result: String
    let size: CGFloat
    var body: some View {
        if result == "ok" {
            Image(systemName: "checkmark.circle.fill").resizable().frame(width: size, height: size).foregroundStyle(.green)
        } else if result == "no" {
            Image(systemName: "xmark.circle.fill").resizable().frame(width: size, height: size).foregroundStyle(.red)
        }
    }
}

private struct Stats: View {
    let state: RoundState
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
