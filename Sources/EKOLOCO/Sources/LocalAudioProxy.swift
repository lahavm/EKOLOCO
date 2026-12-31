import Foundation
import Network

/// Lightweight local `127.0.0.1` HTTP Range proxy using `NWListener`, modeled on
/// `apolo-cutefish`'s `audio_proxy_dao.dart` and `eko-main`'s `stream.rs`.
/// - Uses an ephemeral `URLSession` with no cookies (matching `reqwest` / `InnertubeClient`).
/// - Answers `HEAD` immediately from resolved `contentLength` so `eko-core`'s `RangeHttpSource` opens instantaneously.
/// - Sends `&range=start-end` first, falls back to standard HTTP `Range:` header on 403,
///   then refreshes stream URLs and tries alternate CDN hosts (`mn`/`fvip`).
public final class LocalAudioProxy {
    private struct Registration {
        let videoId: String
        var stream: ResolvedAudioStream
    }

    private let resolver: YTMStreamResolver
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.ekoloco.audioproxy", qos: .userInitiated)
    private var port: UInt16 = 0
    private var registrations: [String: Registration] = [:]
    private var registrationOrder: [String] = []
    private let maxRegistrations = 8
    private let lock = NSLock()
    private let session: URLSession

    public init(resolver: YTMStreamResolver) {
        self.resolver = resolver
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: cfg)
    }

    deinit {
        stop()
        session.invalidateAndCancel()
    }

    public func startIfNeeded() -> UInt16? {
        lock.lock()
        if port != 0 {
            let p = port
            lock.unlock()
            return p
        }
        lock.unlock()

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: params) else { return nil }

        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let p = listener.port?.rawValue {
                    self?.lock.lock()
                    self?.port = p
                    self?.lock.unlock()
                }
                ready.signal()
            case .failed, .cancelled:
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
        _ = ready.wait(timeout: .now() + 2)

        lock.lock()
        let result = port == 0 ? nil : port
        lock.unlock()
        return result
    }

    public func register(videoId: String, stream: ResolvedAudioStream) -> String? {
        guard let port = startIfNeeded() else { return nil }
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        lock.lock()
        registrations[token] = Registration(videoId: videoId, stream: stream)
        registrationOrder.append(token)
        while registrationOrder.count > maxRegistrations {
            let evicted = registrationOrder.removeFirst()
            registrations.removeValue(forKey: evicted)
        }
        lock.unlock()
        return "http://127.0.0.1:\(port)/stream/\(token).m4a"
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        lock.lock()
        port = 0
        registrations.removeAll()
        registrationOrder.removeAll()
        lock.unlock()
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, err in
            guard let self, err == nil, let data,
                  let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            self.processHTTPRequest(requestText, on: conn)
        }
    }

    private func processHTTPRequest(_ raw: String, on conn: NWConnection) {
        let lines = raw.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendSimple(status: "400 Bad Request", on: conn)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimple(status: "400 Bad Request", on: conn)
            return
        }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        let filename = URL(fileURLWithPath: path).lastPathComponent
        let token = filename.replacingOccurrences(of: ".m4a", with: "")

        lock.lock()
        guard let reg = registrations[token] else {
            lock.unlock()
            sendSimple(status: "404 Not Found", on: conn)
            return
        }
        lock.unlock()

        // Answer HEAD instantaneously when we already know Content-Length
        if method == "HEAD", let knownLen = reg.stream.contentLength, knownLen > 0 {
            var header = "HTTP/1.1 200 OK\r\n"
            header += "Content-Type: audio/mp4\r\n"
            header += "Accept-Ranges: bytes\r\n"
            header += "Content-Length: \(knownLen)\r\n"
            header += "Connection: close\r\n\r\n"
            conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in
                conn.cancel()
            })
            return
        }

        let rangeHeader = lines.first { $0.lowercased().hasPrefix("range:") }
            .flatMap { $0.split(separator: ":", maxSplits: 1).last }
            .map { $0.trimmingCharacters(in: .whitespaces) }

        Task {
            await self.forward(method: method, token: token, reg: reg, range: rangeHeader, on: conn, allowRetry: true)
        }
    }

    private func fetchChunk(
        url: URL,
        userAgent: String,
        effectiveRange: String?,
        useQueryRange: Bool
    ) async throws -> (Data, HTTPURLResponse)? {
        var targetURL = url
        var usedQuery = false
        if useQueryRange, let effectiveRange, effectiveRange.lowercased().hasPrefix("bytes=") {
            let spec = effectiveRange.dropFirst(6).trimmingCharacters(in: .whitespaces)
            let urlStr = targetURL.absoluteString
            if !spec.isEmpty, urlStr.contains("googlevideo.com"),
               let rangedURL = URL(string: "\(urlStr)&range=\(spec)") {
                targetURL = rangedURL
                usedQuery = true
            }
        }

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        if !usedQuery, let effectiveRange {
            req.setValue(effectiveRange, forHTTPHeaderField: "Range")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { return nil }
        return (data, http)
    }

    private func forward(
        method: String,
        token: String,
        reg: Registration,
        range: String?,
        on conn: NWConnection,
        allowRetry: Bool
    ) async {
        let effectiveRange = (method == "HEAD" && range == nil) ? "bytes=0-0" : range

        do {
            // Try `&range=start-end` first (matching eko-main stream.rs)
            var result = try await fetchChunk(
                url: reg.stream.url,
                userAgent: reg.stream.userAgent,
                effectiveRange: effectiveRange,
                useQueryRange: true
            )

            // If `&range=` returns 403, immediately retry with standard HTTP `Range:` header
            if let http = result?.1, http.statusCode == 403, effectiveRange != nil {
                result = try await fetchChunk(
                    url: reg.stream.url,
                    userAgent: reg.stream.userAgent,
                    effectiveRange: effectiveRange,
                    useQueryRange: false
                )
            }

            guard let (data, http) = result else {
                sendSimple(status: "502 Bad Gateway", on: conn)
                return
            }

            if http.statusCode == 403 && allowRetry {
                print("[LocalAudioProxy] 403 for \(reg.videoId) range=\(effectiveRange ?? "none"), refreshing stream URL...")
                if let alt = reg.stream.secondHostURL {
                    let altStream = ResolvedAudioStream(
                        url: alt,
                        secondHostURL: nil,
                        itag: reg.stream.itag,
                        mimeType: reg.stream.mimeType,
                        contentLength: reg.stream.contentLength,
                        bitrate: reg.stream.bitrate,
                        sampleRate: reg.stream.sampleRate,
                        userAgent: reg.stream.userAgent,
                        expiresAt: reg.stream.expiresAt
                    )
                    lock.lock()
                    registrations[token] = Registration(videoId: reg.videoId, stream: altStream)
                    lock.unlock()
                    if let altRes = try? await fetchChunk(url: alt, userAgent: altStream.userAgent, effectiveRange: effectiveRange, useQueryRange: true),
                       (200...299).contains(altRes.1.statusCode) {
                        sendChunk(method: method, data: altRes.0, http: altRes.1, knownLen: altStream.contentLength, on: conn)
                        return
                    }
                }
                if let fresh = await resolver.resolve(videoId: reg.videoId, forceRefresh: true) {
                    lock.lock()
                    registrations[token] = Registration(videoId: reg.videoId, stream: fresh)
                    lock.unlock()
                    await forward(method: method, token: token, reg: Registration(videoId: reg.videoId, stream: fresh), range: range, on: conn, allowRetry: false)
                    return
                }
            }

            guard (200...299).contains(http.statusCode) else {
                print("[LocalAudioProxy] Upstream HTTP \(http.statusCode) for \(reg.videoId) range=\(effectiveRange ?? "none")")
                sendSimple(status: "\(http.statusCode) Upstream Error", on: conn)
                return
            }

            sendChunk(method: method, data: data, http: http, knownLen: reg.stream.contentLength, on: conn)
        } catch {
            print("[LocalAudioProxy] Request error for \(reg.videoId): \(error.localizedDescription)")
            sendSimple(status: "502 Bad Gateway", on: conn)
        }
    }

    private func sendChunk(method: String, data: Data, http: HTTPURLResponse, knownLen: Int64?, on conn: NWConnection) {
        if method == "HEAD" {
            let totalLen: String? = http.value(forHTTPHeaderField: "Content-Range")
                .flatMap { $0.split(separator: "/").last.map(String.init) }
                ?? knownLen.map(String.init)
                ?? http.value(forHTTPHeaderField: "Content-Length")
            var header = "HTTP/1.1 200 OK\r\n"
            header += "Content-Type: audio/mp4\r\n"
            header += "Accept-Ranges: bytes\r\n"
            if let totalLen {
                header += "Content-Length: \(totalLen)\r\n"
            }
            header += "Connection: close\r\n\r\n"
            conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in
                conn.cancel()
            })
            return
        }

        let statusText = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
        var header = "HTTP/1.1 \(http.statusCode) \(statusText)\r\n"
        header += "Content-Type: audio/mp4\r\n"
        header += "Accept-Ranges: bytes\r\n"
        header += "Content-Length: \(data.count)\r\n"
        if let cr = http.value(forHTTPHeaderField: "Content-Range") {
            header += "Content-Range: \(cr)\r\n"
        }
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        payload.append(data)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func sendSimple(status: String, on conn: NWConnection) {
        let resp = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
