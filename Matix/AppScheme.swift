import Foundation
import WebKit
import UniformTypeIdentifiers

/// Serves the bundled web app (the `Web` folder) at `matix://app/assets/...`.
///
/// This is the Apple version of Android's WebViewAssetLoader + `serveMedia`:
/// every file comes from inside the app (it works offline), and videos are
/// answered with HTTP Range support so they can seek and loop.
final class AppScheme: NSObject, WKURLSchemeHandler {
    static let scheme = "matix"
    static let host = "app"
    static let startURL = URL(string: "matix://app/assets/app.html")!

    private let root: URL? = Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true)
    private var stopped = Set<ObjectIdentifier>()
    private let lock = NSLock()

    static func isApp(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == scheme && url?.host?.lowercased() == host
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let file = fileURL(for: url) else {
            return fail(task, url: task.request.url, status: 404)
        }
        let range = task.request.value(forHTTPHeaderField: "Range")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.serve(file, range: range, to: task, url: url)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(task)); lock.unlock()
    }

    /// `matix://app/assets/js/x.js` → `<bundle>/Web/js/x.js`. Never leaves the Web folder.
    private func fileURL(for url: URL) -> URL? {
        guard let root, AppScheme.isApp(url) else { return nil }
        var path = url.path
        guard path.hasPrefix("/assets/"), !path.contains("..") else { return nil }
        path.removeFirst("/assets/".count)
        if path.isEmpty { path = "app.html" }
        let file = root.appendingPathComponent(path).standardizedFileURL
        guard file.path.hasPrefix(root.standardizedFileURL.path) else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return file
    }

    private func serve(_ file: URL, range: String?, to task: WKURLSchemeTask, url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: file),
              let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) else {
            return finish(task) { self.fail(task, url: url, status: 404) }
        }
        defer { try? handle.close() }

        var start: Int64 = 0, end = max(size - 1, 0), status = 200
        var headers = [
            "Content-Type": mime(for: file),
            "Accept-Ranges": "bytes",
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache",
        ]
        if let range, let r = parse(range, size: size) {
            start = r.0; end = r.1; status = 206
            headers["Content-Range"] = "bytes \(start)-\(end)/\(size)"
        }
        let length = size == 0 ? 0 : end - start + 1
        headers["Content-Length"] = String(length)

        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        var alive = true
        finish(task) { task.didReceive(response) } orStop: { alive = false }
        guard alive else { return }

        try? handle.seek(toOffset: UInt64(start))
        var left = length
        while left > 0 {
            let chunk = handle.readData(ofLength: Int(min(left, 512 * 1024)))
            if chunk.isEmpty { break }
            left -= Int64(chunk.count)
            finish(task) { task.didReceive(chunk) } orStop: { alive = false }
            if !alive { return }
        }
        finish(task) { task.didFinish() }
        lock.lock(); stopped.remove(ObjectIdentifier(task)); lock.unlock()
    }

    /// Talks to the task on the main thread, and never after WebKit cancelled it (that would crash).
    private func finish(_ task: WKURLSchemeTask, _ work: @escaping () -> Void, orStop: (() -> Void)? = nil) {
        var cancelled = false
        DispatchQueue.main.sync {
            self.lock.lock(); cancelled = self.stopped.contains(ObjectIdentifier(task)); self.lock.unlock()
            if !cancelled { work() }
        }
        if cancelled { orStop?() }
    }

    private func fail(_ task: WKURLSchemeTask, url: URL?, status: Int) {
        let u = url ?? AppScheme.startURL
        if let r = HTTPURLResponse(url: u, statusCode: status, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "text/plain", "Cache-Control": "no-store"]) {
            task.didReceive(r); task.didReceive(Data()); task.didFinish()
        }
    }

    /// "bytes=100-200", "bytes=100-" or "bytes=-500".
    private func parse(_ header: String, size: Int64) -> (Int64, Int64)? {
        guard size > 0, header.hasPrefix("bytes=") else { return nil }
        let parts = header.dropFirst(6).split(separator: ",")[0].split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let a = Int64(parts[0]), b = Int64(parts[1])
        if let a, a < size { return (a, min(b ?? size - 1, size - 1)) }
        if a == nil, let b, b > 0 { return (max(size - b, 0), size - 1) }
        return nil
    }

    private func mime(for file: URL) -> String {
        switch file.pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "mp4": return "video/mp4"
        case "webm": return "video/webm"
        default: return UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
