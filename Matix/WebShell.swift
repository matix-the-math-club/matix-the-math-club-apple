import SwiftUI
import WebKit
import UserNotifications
#if os(iOS)
import UIKit
typealias PlatformRepresentable = UIViewRepresentable
#else
import AppKit
typealias PlatformRepresentable = NSViewRepresentable
#endif

/// What the SwiftUI screen needs to know about the web page.
@MainActor
final class ShellState: ObservableObject {
    @Published var loading = true
    @Published var failed = false
    /// The page's own background colour, used for the areas around it (status bar, home indicator).
    @Published var pageColor: Color = .black
    @Published var pageIsLight = false
    /// True once the page has reported the colour at its top edge; that then wins over its background.
    private var hasTint = false
    /// What the in-app island at the top of the screen shows.
    @Published var island = IslandInfo()
    weak var webView: WKWebView?
    /// A chat to open once the page is ready (from tapping a notification).
    var pendingOpenChat: String?
    private(set) var bridgeReady = false

    func reload() {
        failed = false; loading = true
        webView?.load(URLRequest(url: AppScheme.startURL))
    }

    /// Native → page. The page listens on `MatixAndroid.onmessage`, same as on Android.
    func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("(function(m){var A=window.MatixAndroid;if(A&&A.onmessage)A.onmessage({data:JSON.stringify(m)});})(\(json))")
    }

    func sendNotifyState(_ why: String) {
        Task {
            let allowed = await MatixNotify.allowed()
            send(["t": "notify-state", "why": why, "allowed": allowed])
        }
    }

    func openChat(_ from: String) {
        guard bridgeReady else { pendingOpenChat = from; return }
        send(["t": "open-chat", "from": from])
    }

    func pageSaidHello() {
        bridgeReady = true
        sendNotifyState("hello")
        if let from = pendingOpenChat { pendingOpenChat = nil; openChat(from) }
    }

    func pageReloaded() { bridgeReady = false }

    /// 1.2.8: the same as Android's onTrimMemory / onResume (js/matix-memory.js). While Matix is hidden, or when
    /// the system is short of memory, the page lets go of lesson video decoders and spare 3D renderers; they come
    /// back at the same second when Matix is on screen again. Nothing is reloaded.
    func trimMemory() { webView?.evaluateJavaScript("try{window.mxMemory&&mxMemory.trim();}catch(e){}") }
    func restoreMemory() { webView?.evaluateJavaScript("try{window.mxMemory&&mxMemory.restore();}catch(e){}") }

    /// The colour at the top edge of what is on screen (an orange intro, a light header…), 0–255.
    func setTint(r: Double, g: Double, b: Double) {
        hasTint = true
        pageColor = Color(red: r / 255, green: g / 255, blue: b / 255)
        pageIsLight = (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6
    }

    #if os(iOS)
    func setPageColor(_ color: UIColor?) {
        guard !hasTint, let color else { return }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0.5 else { return }
        pageColor = Color(color); pageIsLight = 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
    #else
    func setPageColor(_ color: NSColor?) {
        guard !hasTint, let c = color?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { return }
        pageColor = Color(c)
        pageIsLight = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.6
    }
    #endif
}

/// The web app inside a WKWebView: the Swift version of Android's MainActivity.
struct WebShell: PlatformRepresentable {
    @ObservedObject var state: ShellState

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    private func makeWebView(_ context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AppScheme(), forURLScheme: AppScheme.scheme)
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        #endif

        // The page talks to "MatixAndroid" on every platform; here it is backed by a WebKit
        // message handler. Main frame only, so a website opened inside the app can't use it.
        let shim = """
        (function(){
          if (window.MatixAndroid) return;
          window.MatixAndroid = {
            onmessage: null,
            postMessage: function(s){ try { webkit.messageHandlers.matix.postMessage(String(s)); } catch (e) {} }
          };
          document.documentElement.classList.add('mx-apple');
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(context.coordinator, name: "matix")
        // Let the page draw to the screen edges; its own CSS keeps the dock above the home indicator.
        let edges = "(function(){var v=document.querySelector('meta[name=viewport]');if(v&&!/viewport-fit/.test(v.content))v.content+=', viewport-fit=cover';})();"
        config.userContentController.addUserScript(WKUserScript(source: edges, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        // Fast taps must not zoom the page: allow panning only, no double-tap or pinch zoom.
        let noZoom = "(function(){var s=document.createElement('style');s.textContent='html{touch-action:pan-x pan-y}';document.head.appendChild(s);})();"
        config.userContentController.addUserScript(WKUserScript(source: noZoom, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Tell the app the colour at the top edge of the page, so the area behind the status bar matches
        // whatever is on screen (the orange intro, a game, a light or dark page) instead of showing a bar.
        let tint = """
        (function(){
          var last='';
          function rgb(c){var m=/rgba?\\(([^)]+)\\)/.exec(c||'');if(!m)return null;var p=m[1].split(/[,\\/ ]+/).map(parseFloat);
            if(p.length<4||isNaN(p[3]))p[3]=1;return p;}
          function pick(){
            var els=document.elementsFromPoint(innerWidth/2,2),over=[];
            for(var i=0;i<els.length;i++){
              var s=getComputedStyle(els[i]);
              if(parseFloat(s.opacity)<0.9||s.visibility==='hidden')continue;
              if(els[i].getBoundingClientRect().width<innerWidth-2)continue;   // cards and buttons are not the page
              var g=/gradient\\(.*?(rgba?\\([^)]+\\))/.exec(s.backgroundImage||'');
              var p=g&&rgb(g[1]),bg=rgb(s.backgroundColor);
              if(!p||(p[3]<0.9&&bg&&bg[3]>p[3]))p=bg;         // faint dots drawn on a plain page: the page is the colour
              if(!p||p[3]<0.05)continue;
              if(p[3]<0.9){over.push(p);continue;}            // a dimming layer (sheet or dialog backdrop)
              for(var k=over.length-1;k>=0;k--){var o=over[k],a=o[3];p=[o[0]*a+p[0]*(1-a),o[1]*a+p[1]*(1-a),o[2]*a+p[2]*(1-a),1];}
              return p.map(Math.round);
            }
            return null;
          }
          setInterval(function(){
            try{var p=pick();if(!p)return;var k=p.slice(0,3).join(',');if(k===last)return;last=k;
              webkit.messageHandlers.matix.postMessage(JSON.stringify({t:'tint',r:p[0],g:p[1],b:p[2]}));}catch(e){}
          },600);
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: tint, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        #if os(iOS)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        #else
        web.setValue(false, forKey: "drawsBackground")
        #endif
        #if DEBUG
        if #available(iOS 16.4, macOS 13.3, *) { web.isInspectable = true }
        #endif
        state.webView = web
        // Follow the page's background so the bars around it match the theme (light or dark).
        context.coordinator.colorWatch = web.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [state] web, _ in
            let color = web.underPageBackgroundColor
            Task { @MainActor in state.setPageColor(color) }
        }
        web.load(URLRequest(url: AppScheme.startURL))
        return web
    }

    #if os(iOS)
    func makeUIView(context: Context) -> WKWebView { makeWebView(context) }
    func updateUIView(_ view: WKWebView, context: Context) {}
    #else
    func makeNSView(context: Context) -> WKWebView { makeWebView(context) }
    func updateNSView(_ view: WKWebView, context: Context) {}
    #endif

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let state: ShellState
        var colorWatch: NSKeyValueObservation?
        init(state: ShellState) { self.state = state }

        // MARK: Page → native (the "MatixAndroid" channel)

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, AppScheme.isApp(message.frameInfo.request.url),
                  let text = message.body as? String, let data = text.data(using: .utf8),
                  let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = m["t"] as? String else { return }
            func str(_ key: String) -> String? { (m[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            func num(_ key: String) -> Double { (m[key] as? NSNumber)?.doubleValue ?? 0 }

            switch type {
            case "hello": state.pageSaidHello()
            case "state": state.sendNotifyState("state")
            case "ask":
                Task {
                    if await MatixNotify.allowed() { state.sendNotifyState("asked") }
                    else if await MatixNotify.ask() { state.sendNotifyState("asked") }
                    else { MatixNotify.openSettings() }
                }
            case "settings": MatixNotify.openSettings()
            case "user": MatixNotify.setUser(str("u"))
            case "stats": MatixErrors.allow((m["on"] as? Bool) ?? true)
            case "seen": MatixNotify.markSeen(num("at"))
            case "notify":
                if let from = str("from") {
                    MatixNotify.showChat(from: from, name: str("name") ?? from, title: str("title"), body: str("body"))
                }
            case "live":
                // Math Learn round progress, shown in the in-app island at the top of the screen.
                if (m["on"] as? Bool) == true {
                    state.island = IslandInfo(inRound: true, title: str("title") ?? "Math Learn", progress: min(max(num("progress"), 0), 1),
                                              points: Int(num("points")), streak: Int(num("streak")),
                                              stats: (m["stats"] as? Bool) ?? true, result: str("result") ?? "")
                } else {
                    state.island = IslandInfo()
                }
            case "tint": state.setTint(r: num("r"), g: num("g"), b: num("b"))
            default: break
            }
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            let scheme = url.scheme?.lowercased() ?? ""
            // Inside frames (embedded videos, games) anything web may load.
            if action.targetFrame?.isMainFrame == false { return decisionHandler(.allow) }
            if AppScheme.isApp(url) || scheme == "about" || scheme == "blob" || scheme == "data" { return decisionHandler(.allow) }
            // Everything else (links to websites, mail, phone) opens outside the app.
            openExternal(url)
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { state.pageReloaded() }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { state.loading = false }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            state.loading = false; state.failed = true
        }

        /// The page's process was killed (low memory): load it again instead of showing a blank screen.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { state.reload() }

        private func openExternal(_ url: URL) {
            let scheme = url.scheme?.lowercased() ?? ""
            guard ["http", "https", "mailto", "tel", "sms"].contains(scheme) else { return }
            #if os(iOS)
            UIApplication.shared.open(url)
            #else
            NSWorkspace.shared.open(url)
            #endif
        }

        // MARK: Windows, dialogs, camera / microphone

        /// `window.open` and target=_blank: open in the browser instead of a second web view.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url {
                if AppScheme.isApp(url) { webView.load(action.request) } else { openExternal(url) }
            }
            return nil
        }

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            // Only the Matix page itself; the system still shows its own camera / microphone prompt.
            decisionHandler(origin.protocol == AppScheme.scheme && origin.host == AppScheme.host && frame.isMainFrame ? .grant : .deny)
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            Dialogs.alert(message, completionHandler)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            Dialogs.confirm(message, completionHandler)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            Dialogs.prompt(prompt, defaultText, completionHandler)
        }

        #if os(macOS)
        /// `<input type="file">` on the Mac (iPhone and iPad show their own picker).
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.begin { completionHandler($0 == .OK ? panel.urls : nil) }
        }
        #endif
    }
}

/// JavaScript alert / confirm / prompt as native dialogs.
@MainActor
enum Dialogs {
    #if os(iOS)
    private static var top: UIViewController? {
        var vc = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = vc?.presentedViewController { vc = next }
        return vc
    }

    static func alert(_ message: String, _ done: @escaping () -> Void) {
        guard let top else { return done() }
        let a = UIAlertController(title: "Matix the Math Club", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in done() })
        top.present(a, animated: true)
    }

    static func confirm(_ message: String, _ done: @escaping (Bool) -> Void) {
        guard let top else { return done(false) }
        let a = UIAlertController(title: "Matix the Math Club", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in done(true) })
        top.present(a, animated: true)
    }

    static func prompt(_ message: String, _ text: String?, _ done: @escaping (String?) -> Void) {
        guard let top else { return done(nil) }
        let a = UIAlertController(title: "Matix the Math Club", message: message, preferredStyle: .alert)
        a.addTextField { $0.text = text }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in done(a.textFields?.first?.text) })
        top.present(a, animated: true)
    }
    #else
    static func alert(_ message: String, _ done: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = "Matix the Math Club"; a.informativeText = message
        a.runModal(); done()
    }

    static func confirm(_ message: String, _ done: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = "Matix the Math Club"; a.informativeText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        done(a.runModal() == .alertFirstButtonReturn)
    }

    static func prompt(_ message: String, _ text: String?, _ done: @escaping (String?) -> Void) {
        let a = NSAlert(); a.messageText = "Matix the Math Club"; a.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = text ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        done(a.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
    }
    #endif
}
