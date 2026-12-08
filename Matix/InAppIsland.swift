import SwiftUI

/// What the page last told us about a Math Learn round.
struct IslandInfo: Equatable {
    var inRound = false
    var title = ""
    var progress = 0.0   // 0...1 through the round
    var points = 0
    var streak = 0
    var stats = true     // false in the level check, which has no points or streak
    var result = ""      // "ok" (correct), "no" (incorrect) or "" (not answered yet)
}

#if os(iOS)
import UIKit

/// Matix's own island, drawn by the app around the Dynamic Island so it works while Matix is open
/// (iOS hides the system one for the app that is on screen).
///  - Opening Matix: it grows to show the Matix logo, then tucks away.
///  - During a round: progress on the left of the island, streak on the right.
///  - After each answer: it grows green for "Correct!" or red for "Incorrect".
/// On an iPhone without a Dynamic Island it is a pill just under the status bar.
struct InAppIsland: View {
    @ObservedObject var shell: ShellState
    private enum Big { case none, logo, result }
    @State private var big = Big.none
    @State private var turn = 0

    private static let orange = Color(red: 0.976, green: 0.451, blue: 0.086)
    var body: some View {
        // Read the top inset from the layout (the reader itself stays inside the safe area).
        GeometryReader { geo in
            island(topInset: geo.safeAreaInsets.top).ignoresSafeArea()
        }
        .allowsHitTesting(false)
    }

    private func island(topInset: CGFloat) -> some View {
        let info = shell.island
        let hasIsland = topInset >= 51            // iPhones with a Dynamic Island
        let islandH: CGFloat = 37
        let open = big != .none
        let ok = info.result == "ok"
        let tint: Color = big == .result ? (ok ? .green : .red) : InAppIsland.orange

        return VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // compact: sits either side of the real island
                HStack {
                    Ring(progress: info.progress).frame(width: 18, height: 18)
                    Spacer()
                    Text(info.stats ? "🔥\(info.streak)" : "\(Int((info.progress * 100).rounded()))%").font(.caption2.bold().monospacedDigit()).foregroundStyle(.white)
                        .lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 7)
                .frame(height: islandH)
                .opacity(!open && info.inRound ? 1 : 0)

                // expanded: content sits below the real island
                HStack(spacing: 12) {
                    if big == .logo {
                        Image("Logo").resizable().frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Matix the Math Club").font(.headline)
                            Text("Ready to math").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                        }
                    } else {
                        Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .resizable().frame(width: 38, height: 38).foregroundStyle(tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ok ? "Correct!" : "Incorrect").font(.headline).foregroundStyle(tint)
                            Text(info.stats ? "⭐ \(info.points)   🔥 \(info.streak)" : (ok ? "Nice one" : "Keep going")).font(.subheadline.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, hasIsland ? islandH + 6 : 12)
                .padding(.bottom, 14)
                .opacity(open ? 1 : 0)
            }
            .frame(width: open ? 340 : (info.inRound ? 168 : 126), height: open ? (hasIsland ? 104 : 68) : islandH, alignment: .top)
            .background(.black, in: RoundedRectangle(cornerRadius: open ? 36 : islandH / 2, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: open ? 36 : islandH / 2, style: .continuous)
                .strokeBorder(tint.opacity(open ? 0.9 : 0), lineWidth: 1.5))
            .shadow(color: .black.opacity(open ? 0.35 : 0), radius: 18, y: 8)
            // hidden when there is nothing to show (and always when collapsed on phones without an island)
            .opacity(open || (info.inRound && hasIsland) ? 1 : 0)
            .padding(.top, hasIsland ? (topInset >= 62 ? 14 : 11) : topInset + 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: big)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: info.inRound)
        .onChange(of: shell.loading) { _, loading in if !loading { show(.logo, for: 2.4) } }
        .onChange(of: info.result) { _, result in if !result.isEmpty { show(.result, for: 1.7) } }
    }

    private func show(_ what: Big, for seconds: Double) {
        turn += 1
        let mine = turn
        big = what
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if turn == mine { big = .none } }
    }

    private struct Ring: View {
        let progress: Double
        var body: some View {
            ZStack {
                Circle().stroke(.white.opacity(0.22), lineWidth: 3)
                Circle().trim(from: 0, to: max(progress, 0.02))
                    .stroke(InAppIsland.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}
#endif
