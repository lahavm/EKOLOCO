import Foundation

/// Direct Innertube API client ported from `eko-main`'s working `innertube.rs` / `stream.rs`.
/// - Uses an ephemeral `URLSession` with no cookie jar (prevents `too many HTTP redirects`).
/// - Fetches & caches `visitorData` from `https://music.youtube.com`.
/// - Automatically falls back from `www.youtube.com` to `music.youtube.com` on connection errors
///   (matching `eko-main/src-tauri/crates/eko-net/src/ytm/stream.rs`).
public final class InnertubeClient {
    public struct ClientProfile {
        public let name: String
        public let clientId: String
        public let version: String
        public let host: String
        public let userAgent: String
        public let origin: String
        public let deviceMake: String?
        public let deviceModel: String?
        public let osName: String?
        public let osVersion: String?
        public let androidSdkVersion: Int?
    }

    public static let webOrigin = "https://music.youtube.com"
    public static let consentCookie = "SOCS=CAISAiAD"
    public static let webUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"

    public static let webRemix = ClientProfile(
        name: "WEB_REMIX",
        clientId: "67",
        version: "1.20261006.10.00",
        host: "music.youtube.com",
        userAgent: webUserAgent,
        origin: "https://music.youtube.com",
        deviceMake: nil,
        deviceModel: nil,
        osName: nil,
        osVersion: nil,
        androidSdkVersion: nil
    )

    public static let visionOS = ClientProfile(
        name: "VISIONOS",
        clientId: "101",
        version: "1.02",
        host: "www.youtube.com",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        origin: "https://www.youtube.com",
        deviceMake: "Apple",
        deviceModel: "RealityDevice17,1",
        osName: "visionOS",
        osVersion: "26.5.23O471",
        androidSdkVersion: nil
    )

    public static let iOS = ClientProfile(
        name: "IOS",
        clientId: "5",
        version: "20.10.4",
        host: "www.youtube.com",
        userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        origin: "https://www.youtube.com",
        deviceMake: "Apple",
        deviceModel: "iPhone16,2",
        osName: "iPhone",
        osVersion: "18.3.2.22D82",
        androidSdkVersion: nil
    )

    public static let androidVR = ClientProfile(
        name: "ANDROID_VR",
        clientId: "28",
        version: "1.62.27",
        host: "www.youtube.com",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
        origin: "https://www.youtube.com",
        deviceMake: "Oculus",
        deviceModel: "Quest 3",
        osName: "Android",
        osVersion: "12L",
        androidSdkVersion: 32
    )

    private let session: URLSession
    private let lock = NSLock()
    private var cachedVisitorData: String?
    private var cachedVersion: String?
    private var fetchedAt: Date = .distantPast
    private var lastFailAt: Date = .distantPast

    public init() {
        // Ephemeral session without persistent cookie storage avoids YouTube redirect loops.
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: cfg)
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// Fetches `VISITOR_DATA` (matching `eko-main/src-tauri/crates/eko-net/src/ytm/innertube.rs`).
    public func visitorData(fresh: Bool = false) async -> String? {
        lock.lock()
        let isFreshEnough = !fresh
            && !(cachedVisitorData ?? "").isEmpty
            && Date().timeIntervalSince(fetchedAt) < 24 * 60 * 60
        let backingOff = !fresh && Date().timeIntervalSince(lastFailAt) < 30
        let existing = cachedVisitorData
        lock.unlock()

        if isFreshEnough || backingOff {
            return existing
        }

        guard let url = URL(string: Self.webOrigin) else { return existing }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(Self.consentCookie, forHTTPHeaderField: "Cookie")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.timeoutInterval = 20

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                lock.lock(); lastFailAt = Date(); lock.unlock()
                return existing
            }

            var foundVD: String?
            if let setCookies = http.allHeaderFields.first(where: { "\($0.key)".lowercased() == "set-cookie" })?.value as? String,
               let range = setCookies.range(of: "__Secure-YEC=") {
                let tail = setCookies[range.upperBound...]
                let token = tail.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) }
                if let token, !token.isEmpty {
                    foundVD = token
                }
            }

            let html = String(data: data, encoding: .utf8) ?? ""
            if foundVD == nil {
                foundVD = Self.between(html, start: "\"VISITOR_DATA\":\"", end: "\"")
            }
            let ver = Self.between(html, start: "\"INNERTUBE_CLIENT_VERSION\":\"", end: "\"")
                ?? Self.between(html, start: "\"INNERTUBE_CONTEXT_CLIENT_VERSION\":\"", end: "\"")

            if let vd = foundVD, !vd.isEmpty {
                lock.lock()
                cachedVisitorData = vd
                if let ver, !ver.isEmpty { cachedVersion = ver }
                fetchedAt = Date()
                lock.unlock()
                return vd
            }
        } catch {
            print("[Innertube] visitorData fetch failed: \(error.localizedDescription)")
        }

        lock.lock(); lastFailAt = Date(); lock.unlock()
        return existing
    }

    public func post(
        endpoint: String,
        body: [String: Any],
        profile: ClientProfile = InnertubeClient.webRemix,
        language: String = "en",
        forceFreshVisitorData: Bool = false
    ) async -> [String: Any]? {
        let vd = await visitorData(fresh: forceFreshVisitorData)

        let effectiveVersion: String
        if profile.name == "WEB_REMIX", let cv = cachedVersion, !cv.isEmpty {
            effectiveVersion = cv
        } else {
            effectiveVersion = profile.version
        }

        var clientDict: [String: Any] = [
            "clientName": profile.name,
            "clientVersion": effectiveVersion,
            "userAgent": profile.userAgent,
            "hl": language,
            "gl": "US"
        ]
        if let make = profile.deviceMake { clientDict["deviceMake"] = make }
        if let model = profile.deviceModel { clientDict["deviceModel"] = model }
        if let osName = profile.osName { clientDict["osName"] = osName }
        if let osVer = profile.osVersion { clientDict["osVersion"] = osVer }
        if let sdk = profile.androidSdkVersion { clientDict["androidSdkVersion"] = sdk }
        if let vd, !vd.isEmpty { clientDict["visitorData"] = vd }

        var fullBody = body
        fullBody["context"] = ["client": clientDict]
        guard let encodedBody = try? JSONSerialization.data(withJSONObject: fullBody) else {
            return nil
        }

        // Exact fallback from eko-main/src-tauri/crates/eko-net/src/ytm/stream.rs:
        // Try primary host first (e.g. www.youtube.com), then fall back to music.youtube.com!
        var hosts: [(host: String, origin: String)] = [(profile.host, profile.origin)]
        if profile.host != "music.youtube.com" {
            hosts.append(("music.youtube.com", Self.webOrigin))
        }

        for target in hosts {
            guard let url = URL(string: "https://\(target.host)/youtubei/v1/\(endpoint)?prettyPrint=false") else {
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(target.origin, forHTTPHeaderField: "Origin")
            request.setValue(target.origin + "/", forHTTPHeaderField: "Referer")
            request.setValue(profile.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
            request.setValue(effectiveVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
            request.setValue(Self.consentCookie, forHTTPHeaderField: "Cookie")
            if let vd, !vd.isEmpty {
                request.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id")
            }
            request.httpBody = encodedBody

            do {
                let (data, resp) = try await session.data(for: request)
                guard let http = resp as? HTTPURLResponse else { continue }
                guard (200...299).contains(http.statusCode) else {
                    print("[Innertube] \(endpoint) (\(profile.name)@\(target.host)) HTTP \(http.statusCode)")
                    continue
                }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let rc = json["responseContext"] as? [String: Any],
                       let freshVD = rc["visitorData"] as? String, !freshVD.isEmpty {
                        lock.lock()
                        cachedVisitorData = freshVD
                        fetchedAt = Date()
                        lock.unlock()
                    }
                    return json
                }
                return nil
            } catch {
                print("[Innertube] \(endpoint) (\(profile.name)@\(target.host)) error: \(error.localizedDescription)")
                continue
            }
        }
        return nil
    }

    private static func between(_ src: String, start: String, end: String) -> String? {
        guard let i = src.range(of: start) else { return nil }
        let rest = src[i.upperBound...]
        guard let j = rest.range(of: end) else { return nil }
        return String(rest[..<j.lowerBound])
    }
}
