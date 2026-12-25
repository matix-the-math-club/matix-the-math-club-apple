import Foundation
import PostHog

/// Crashes of the native iPhone, iPad and Mac app, sent to PostHog (project matix, EU, through our own
/// address). The page (Web/app.html) sends its own errors through Web/js/matix-stats.js.
///
/// Privacy first, many members are children:
///  - only crashes are sent: no screens, taps, app opens, replay, surveys, flags or push tokens
///  - no id that points to a device: the SDK always wants to save one, so it gets the same fixed one
///    everywhere (sameForEveryone), and every crash is sent with its own new random id, so two crashes
///    can't be linked. No person profiles, identify() is never called.
///  - a crash holds the exception, the stack, the Matix version, the device model and the system
///    version (keep); messages and stacks go through scrub
///  - "Allow anonymous usage stats" and Do Not Track turn it off: the page says so with {t:'stats'}
/// The package is added with only its CrashReporting part (project settings), so its screen recording and
/// surveys code is not in the app at all.
/// A crash is sent the next time the app opens. Nothing is caught while Xcode's debugger is attached.
enum MatixErrors {
    /// Public by design: it can only send events (the same key as js/matix-stats.js).
    private static let key = "phc_uW9cFRcjpGrJMHege6S2uRkjTf8QhUkzTjgYT39ASJvY"
    private static let host = "https://t.matixthemathclub.com"
    private static let kOn = "matix_errors_on"
    private static let sameForEveryone = UUID(uuidString: "00000000-0000-4000-8000-000000000000")!

    static var on: Bool { UserDefaults.standard.object(forKey: kOn) as? Bool ?? true }

    /// From MatixApp, before any window, so crashes while the app opens are seen too.
    static func start() {
        let c = PostHogConfig(projectToken: key, host: host)
        c.optOut = !on
        c.errorTrackingConfig.autoCapture = true
        c.personProfiles = .never
        c.setDefaultPersonProperties = false
        c.captureApplicationLifecycleEvents = false
        c.captureScreenViews = false
        c.enableSwizzling = false
        c.preloadFeatureFlags = false
        c.sendFeatureFlagEvent = false
        c.disableGeoIp = true
        #if os(iOS)
        c.captureElementInteractions = false
        #endif
        #if os(iOS) || os(macOS)
        c.capturePushNotificationSubscriptions = false
        c.capturePushNotificationOpened = false
        #endif
        c.getAnonymousId = { _ in sameForEveryone }
        c.setBeforeSend({ clean($0) })
        PostHogSDK.shared.setup(c)
        // The SDK remembers an opt-out by itself: make sure it matches our own switch.
        if on { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
        #if DEBUG
        // Test on a Mac, without Xcode attached:  open Matix.app --args -MatixTestCrash
        // then open the app normally once: "MATIX TEST" shows up in PostHog a few minutes later.
        if ProcessInfo.processInfo.arguments.contains("-MatixTestCrash") { matixTestCrash() }
        #endif
    }

    #if DEBUG
    @inline(never) private static func matixTestCrash() { fatalError("MATIX TEST apple native (safe to ignore)") }
    #endif

    /// The switch in the page.
    static func allow(_ allowed: Bool) {
        if allowed == on { return }
        UserDefaults.standard.set(allowed, forKey: kOn)
        if allowed { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
    }

    // MARK: privacy filter

    private static let keep: Set<String> = [
        "$exception_level", "$app_version", "$app_build", "$device_type", "$device_manufacturer",
        "$device_model", "$os_name", "$os_version", "$lib", "$lib_version", "$geoip_disable",
        "$debug_images",
    ]

    /// Everything the SDK wants to send comes through here.
    static func clean(_ e: PostHogEvent) -> PostHogEvent? {
        guard on, e.event == "$exception" else { return nil }
        var p = e.properties.filter { keep.contains($0.key) }
        // Which app files were loaded (needed to read a stack): names and ids only, a Mac path can hold a user name.
        if let images = p["$debug_images"] as? [[String: Any]] {
            p["$debug_images"] = images.map { $0.mapValues { (v: Any) -> Any in
                if let s = v as? String, s.contains("/") { return (s as NSString).lastPathComponent }
                return v
            } }
        } else { p["$debug_images"] = nil }
        p["$exception_list"] = scrubAll(e.properties["$exception_list"] ?? [Any]())
        p["platform"] = "apple"
        p["app_version"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        e.properties = p
        e.distinctId = UUID().uuidString
        return e
    }

    /// The exception list: every piece of text in it, however deep.
    static func scrubAll(_ v: Any) -> Any {
        if let s = v as? String { return String(scrub(s.replacingOccurrences(of: "/Users/[^/]+", with: "/Users/[user]", options: .regularExpression)).prefix(1000)) }
        if let d = v as? [String: Any] { return d.mapValues(scrubAll) }
        if let a = v as? [Any] { return a.map(scrubAll) }
        return v
    }

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are fixed, so this never fails.
        return try! NSRegularExpression(pattern: p, options: o)
    }
    private static let dbURL = re(#"(https?://[^/\s"'<>]*(?:firebaseio\.com|firebasedatabase\.app))(/[^\s"'<>?#]*)?(\?[^\s"'<>#]*)?(#[^\s"'<>]*)?"#, .caseInsensitive)
    private static let email = re(#"[A-Za-z0-9._%+\-]+(?:@|%40)[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#)
    private static let auth = re(#"((?:[?&#]|\b)(?:auth|access_token|id_token|idToken|token|key)=)[^&#\s"'<>]+"#, .caseInsensitive)
    private static let bearer = re(#"(Bearer\s+)[A-Za-z0-9._\-]+"#, .caseInsensitive)
    private static let code8Dash = re(#"\b[2-9A-HJKMNP-Z]{4}[\-\x{2010}-\x{2015} ][2-9A-HJKMNP-Z]{4}\b"#, .caseInsensitive)
    private static let code8 = re(#"\b[2-9A-HJKMNP-Za-hjkmnp-z]{8}\b"#)
    private static let code6 = re(#"\b\d{6}\b"#)
    private static let userPath = re(#"(/(?:members|authCodes|emailIndex|profiles|roles|bans|points|follows|friends|friendReq|chats|notifications|e2eKeys|teachers|school_admins|student_of|site_prefs|deletion_backups|member_notes|profile_comments|progress|learn))/[^\s"'<>]*"#)

    private static func replace(_ r: NSRegularExpression, _ s: String, _ f: (NSTextCheckingResult, NSString) -> String) -> String {
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in r.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += f(m, ns)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, _ ns: NSString) -> String {
        let r = m.range(at: i)
        return r.location == NSNotFound ? "" : ns.substring(with: r)
    }

    /// Text from messages, exception values and breadcrumbs, with private bits taken out.
    static func scrub(_ s: String) -> String {
        if s.isEmpty { return s }
        var t = replace(dbURL, s) { m, ns in
            let first = group(m, 2, ns).split(separator: "/").first.map(String.init) ?? ""
            let node = first.hasSuffix(".json") ? String(first.dropLast(5)) : first
            return group(m, 1, ns) + (node.isEmpty ? "" : "/" + node)
        }
        t = replace(email, t) { _, _ in "[email]" }
        t = replace(auth, t) { m, ns in group(m, 1, ns) + "[filtered]" }
        t = replace(bearer, t) { m, ns in group(m, 1, ns) + "[filtered]" }
        t = replace(userPath, t) { m, ns in group(m, 1, ns) + "/[filtered]" }
        t = replace(code8Dash, t) { _, _ in "[code]" }
        t = replace(code8, t) { m, ns in
            let v = ns.substring(with: m.range)
            return (v.rangeOfCharacter(from: .decimalDigits) != nil || v == v.uppercased()) ? "[code]" : v
        }
        t = replace(code6, t) { _, _ in "[code]" }
        return t
    }
}
