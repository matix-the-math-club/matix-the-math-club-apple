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

    /// The error reporters start first, before any window, so they see launch crashes (MatixErrors.swift: PostHog, MatixSentry.swift: Sentry).
    init() { MatixErrors.start(); MatixSentry.start() }

    var body: some Scene {
        WindowGroup {
            RootView(shell: shell)
                .onAppear { AppDelegate.shell = shell }
                #if os(iOS)
                // iOS is short of memory: the page lets go of what it can rebuild (js/matix-memory.js)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in shell.trimMemory() }
                #endif
        }
        .onChange(of: phase) { _, now in
            MatixNotify.setForeground(now == .active)
            if now == .active { shell.sendNotifyState("resume"); shell.restoreMemory() } else { MatixNotify.schedule() }
            if now == .background { shell.trimMemory() }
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
            shell.pageColor.ignoresSafeArea()
            // The area around the page (behind the status bar and Dynamic Island, and beside it on a
            // folding iPhone) is painted in the page's own colour, so there are no bars or cut corners.
            WebShell(state: shell)
                // The page runs to the bottom edge (its own dock keeps clear of the home indicator).
                .ignoresSafeArea(.container, edges: .bottom)
            if shell.loading { Splash().transition(.opacity) }
            if shell.failed { LoadError { shell.reload() }.transition(.opacity) }
            #if os(iOS)
            InAppIsland(shell: shell)
            #endif
        }
        .animation(.easeOut(duration: 0.25), value: shell.loading)
        .animation(.easeOut(duration: 0.25), value: shell.failed)
        .animation(.easeOut(duration: 0.2), value: shell.pageIsLight)
        // Dark status-bar text on a light page, light text on a dark one.
        .preferredColorScheme(shell.pageIsLight ? .light : .dark)
    }
}

private struct Splash: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("Logo").resizable().frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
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
