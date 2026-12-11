import Foundation
import Sentry

/// MAT-24: Sentry error reporting (crashes and app hangs) for the native iPhone and Mac app.
/// The web layer (Web/app.html) reports through Web/js/matix-sentry.js to the same project.
///
/// Privacy first, many members are children:
///  - no default PII, no user id, no screenshots or view hierarchy, no session replay, no profiling
///  - beforeSend / beforeBreadcrumb remove email addresses, one-time codes (6 digits or 8 characters
///    with or without the dash), auth tokens, and cut database URLs down to the host and the first
///    path part (/members, never /members/<name>)
///  - console breadcrumbs are dropped
enum MatixSentry {
    private static let dsn = "https://95fe6cfc8c4fd98c73cc680df688a8c0@o4512582216515584.ingest.de.sentry.io/4512582281658448"

    static func start() {
        SentrySDK.start { o in
            o.dsn = dsn
            o.releaseName = "matix@1.2.5+35"
            o.environment = "production"
            o.sendDefaultPii = false
            o.sampleRate = 1.0
            o.tracesSampleRate = 0.1
            o.enableAppHangTracking = true
            #if os(iOS)
            o.attachScreenshot = false
            o.attachViewHierarchy = false
            o.enableUserInteractionTracing = false
            o.sessionReplay.sessionSampleRate = 0
            o.sessionReplay.onErrorSampleRate = 0
            #endif
            // Profiling stays off: configureProfiling is never set.
            o.beforeSend = { event in scrubEvent(event) }
            o.beforeBreadcrumb = { crumb in scrubCrumb(crumb) }
        }
        // One tag for the iPhone and Mac app (the web layer uses apple-webview); Sentry's os context says which.
        SentrySDK.configureScope { scope in scope.setTag(value: "apple", key: "platform") }
        // TEMPORARY (MAT-24 check): a debug build sends one test event, once per install. Remove after the check.
        #if DEBUG
        if !UserDefaults.standard.bool(forKey: "mx_sentry_test_sent") {
            SentrySDK.capture(message: "matix apple test")
            UserDefaults.standard.set(true, forKey: "mx_sentry_test_sent")
        }
        #endif
    }

    // MARK: privacy filter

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
    private static func scrubOpt(_ s: String?) -> String? { s.map(scrub) }
    private static func scrubDict(_ d: [String: Any]?) -> [String: Any]? {
        guard let d = d else { return nil }
        var out = d
        for (k, v) in d { if let s = v as? String { out[k] = scrub(s) } }
        return out
    }

    private static func scrubEvent(_ event: Event) -> Event? {
        event.user = nil
        if let m = event.message {
            let clean = SentryMessage(formatted: scrub(m.formatted))
            clean.message = scrubOpt(m.message)
            clean.params = m.params?.map(scrub)
            event.message = clean
        }
        event.exceptions?.forEach { $0.value = scrubOpt($0.value) }
        if let r = event.request {
            r.url = scrubOpt(r.url)
            r.queryString = nil
            r.fragment = nil
            r.cookies = nil
        }
        event.transaction = scrubOpt(event.transaction)
        event.breadcrumbs = event.breadcrumbs?.compactMap { scrubCrumb($0) }
        event.extra = scrubDict(event.extra)
        return event
    }

    private static func scrubCrumb(_ b: Breadcrumb) -> Breadcrumb? {
        if b.category == "console" || b.category.hasPrefix("console.") { return nil }
        b.message = scrubOpt(b.message)
        if let d = b.data {
            for (k, v) in d { if let s = v as? String { b.setData(value: scrub(s), key: k) } }
        }
        return b
    }
}
