import SwiftUI
import UserNotifications

@main
struct MatixApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    @StateObject private var shell = ShellState()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(shell: shell)
                .onAppear { AppDelegate.shell = shell }
                // matix://open/learn from the Dynamic Island just brings the app forward on the round.
                .onOpenURL { _ in }
        }
        .onChange(of: phase) { _, now in
            MatixNotify.setForeground(now == .active)
            if now == .active { shell.sendNotifyState("resume") } else { MatixNotify.schedule() }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Reload") { shell.reload() }.keyboardShortcut("r")
            }
        }
        #endif
    }
}

/// The web app, with native Liquid Glass for the launch and "could not load" screens.
struct RootView: View {
    @ObservedObject var shell: ShellState

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Stays inside the safe area, so the page clears the Dynamic Island, the home
            // indicator and the hinge/cut-outs of a folding iPhone; it re-lays out on every resize.
            WebShell(state: shell)
            if shell.loading { Splash().transition(.opacity) }
            if shell.failed { LoadError { shell.reload() }.transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: shell.loading)
        .animation(.easeOut(duration: 0.25), value: shell.failed)
        .preferredColorScheme(.dark)
    }
}

private struct Splash: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("MATIX").font(.system(size: 34, weight: .black, design: .rounded)).tracking(4)
                ProgressView().controlSize(.large)
            }
            .padding(34)
            .glassCard()
        }
    }
}

private struct LoadError: View {
    let retry: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(.orange)
                Text("Matix could not load").font(.title3.bold())
                Text("Please try again.").foregroundStyle(.secondary)
                Button("Retry", action: retry).glassButton()
            }
            .padding(30)
            .glassCard()
        }
    }
}

extension View {
    /// Liquid Glass on iOS / macOS 26 and later, a soft blurred material before that.
    @ViewBuilder func glassCard() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: 30))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
    }

    @ViewBuilder func glassButton() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
}

// MARK: App delegate: notifications

#if os(iOS)
typealias PlatformAppDelegate = UIApplicationDelegate
#else
typealias PlatformAppDelegate = NSApplicationDelegate
#endif

final class AppDelegate: NSObject, PlatformAppDelegate, UNUserNotificationCenterDelegate {
    @MainActor static weak var shell: ShellState?

    #if os(iOS)
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        start(); return true
    }
    #else
    func applicationDidFinishLaunching(_ notification: Notification) { start() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    #endif

    private func start() {
        UNUserNotificationCenter.current().delegate = self
        MatixNotify.registerBackground()
    }

    /// Tapping a Math Chat notification opens that chat.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let from = response.notification.request.content.userInfo[MatixNotify.openChatKey] as? String else { return }
        await MainActor.run {
            if let shell = AppDelegate.shell { shell.openChat(from) }
        }
    }

    /// Show the banner even while the app is open (the page only asks when you are not in that chat).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
