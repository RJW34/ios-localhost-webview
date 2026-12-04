import Foundation
import Swifter

/// A loopback HTTP server that reverse-proxies every request to a target site
/// chosen at runtime. The WKWebView loads http://localhost:<port>/, so the
/// page origin is "localhost" — the one origin Firebase authorizes for
/// Google / X sign-in — while the content still comes from the target.
///
/// The target host is entered by the user on first launch and stored on the
/// device; it is never compiled in. Only HTTP is proxied here — a site's
/// WebSocket (e.g. a game socket) and third-party sign-in popups go direct.
final class LocalProxyServer {
    static let shared = LocalProxyServer()

    /// Loopback port, loaded as http://localhost:<port>/ ("localhost", not
    /// "127.0.0.1", because that is the name on Firebase's authorized list).
    let port: UInt16 = 8793

    private var upstreamScheme = "https"
    private var upstreamHost = ""
    private var upstreamPort: Int?        // nil = scheme default (443/80)
    private var started = false

    private let server = HttpServer()
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 60
        return URLSession(configuration: cfg)
    }()

    private let dropRequestHeaders: Set<String> = [
        "host", "content-length", "connection", "keep-alive", "proxy-connection",
        "transfer-encoding", "upgrade", "accept-encoding"
    ]
    private let dropResponseHeaders: Set<String> = [
        "connection", "keep-alive", "proxy-connection", "transfer-encoding",
        "upgrade", "content-length", "content-encoding",
        "content-security-policy", "content-security-policy-report-only",
        "x-frame-options", "strict-transport-security"
    ]

    private init() {
        server.listenAddressIPv4 = "127.0.0.1"    // loopback only
        server.middleware.append { [weak self] request in
            guard let self = self else { return .internalServerError }
            return self.proxy(request)
        }
    }

    /// Point the proxy at `base` (e.g. https://example.com) and start once.
    func configureAndStart(base: URL) {
        upstreamScheme = base.scheme ?? "https"
        upstreamHost = base.host ?? ""
        upstreamPort = base.port
        guard !started else { return }
        do {
            try server.start(port, forceIPv4: true, priority: .userInitiated)
            started = true
            NSLog("[proxy] http://localhost:\(port)/ -> \(upstreamScheme)://\(upstreamHost)")
        } catch {
            NSLog("[proxy] failed to start: \(error)")
        }
    }

    /// Update the target without restarting the server (server stays on one port).
    func retarget(base: URL) {
        upstreamScheme = base.scheme ?? "https"
        upstreamHost = base.host ?? ""
        upstreamPort = base.port
    }

    // MARK: - Proxy

    private func proxy(_ request: HttpRequest) -> HttpResponse {
        guard !upstreamHost.isEmpty, let url = upstreamURL(for: request) else {
            return .raw(502, "Bad Gateway", ["Content-Type": "text/plain"]) {
                try $0.write([UInt8]("no target configured".utf8))
            }
        }

        var req = URLRequest(url: url)
        req.httpMethod = request.method
        for (name, value) in request.headers where !dropRequestHeaders.contains(name.lowercased()) {
            req.setValue(value, forHTTPHeaderField: name)
        }
        if !request.body.isEmpty {
            req.httpBody = Data(request.body)
        }

        let sem = DispatchSemaphore(value: 0)
        var body = Data()
        var http: HTTPURLResponse?
        var failure: Error?
        let task = session.dataTask(with: req) { data, response, error in
            body = data ?? Data()
            http = response as? HTTPURLResponse
            failure = error
            sem.signal()
        }
        task.resume()
        sem.wait()

        if let failure = failure {
            NSLog("[proxy] \(request.method) \(request.path) failed: \(failure)")
            return .raw(502, "Bad Gateway", ["Content-Type": "text/plain"]) {
                try $0.write([UInt8]("upstream error: \(failure.localizedDescription)".utf8))
            }
        }
        guard let http = http else {
            return .raw(502, "Bad Gateway", ["Content-Type": "text/plain"]) {
                try $0.write([UInt8]("no response".utf8))
            }
        }

        var headers = [String: String]()
        for (rawKey, rawValue) in http.allHeaderFields {
            guard let key = rawKey as? String, let value = rawValue as? String else { continue }
            let lower = key.lowercased()
            if dropResponseHeaders.contains(lower) { continue }
            if lower == "location" {
                headers[key] = rewriteLocation(value)
            } else if lower == "set-cookie" {
                headers[key] = stripCookieDomain(value)
            } else {
                headers[key] = value
            }
        }
        headers["Content-Length"] = String(body.count)

        let status = http.statusCode
        let bytes = [UInt8](body)
        return .raw(status, reason(for: status), headers) { try $0.write(bytes) }
    }

    private var originString: String {
        if let p = upstreamPort { return "\(upstreamScheme)://\(upstreamHost):\(p)" }
        return "\(upstreamScheme)://\(upstreamHost)"
    }

    private func upstreamURL(for request: HttpRequest) -> URL? {
        var comps = URLComponents()
        comps.scheme = upstreamScheme
        comps.host = upstreamHost
        comps.port = upstreamPort
        let rawPath = String(request.path.split(separator: "?", maxSplits: 1).first ?? "")
        comps.percentEncodedPath = rawPath.isEmpty ? "/" : rawPath
        if !request.queryParams.isEmpty {
            comps.queryItems = request.queryParams.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        return comps.url
    }

    private func rewriteLocation(_ value: String) -> String {
        let origin = originString
        if value.hasPrefix(origin) {
            let rest = String(value.dropFirst(origin.count))
            return "http://localhost:\(port)" + (rest.isEmpty ? "/" : rest)
        }
        return value
    }

    private func stripCookieDomain(_ value: String) -> String {
        value
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.lowercased().hasPrefix("domain=") }
            .joined(separator: "; ")
    }

    private func reason(for status: Int) -> String {
        HTTPURLResponse.localizedString(forStatusCode: status).capitalized
    }
}
