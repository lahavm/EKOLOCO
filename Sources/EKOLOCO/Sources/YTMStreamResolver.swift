import Foundation

/// Resolved direct audio stream matching `eko-main`'s `stream.rs`.
public struct ResolvedAudioStream {
    public let url: URL
    public let secondHostURL: URL?
    public let itag: Int
    public let mimeType: String
    public let contentLength: Int64?
    public let bitrate: Int?
    public let sampleRate: Int?
    public let userAgent: String
    public let expiresAt: Date

    public var isExpired: Bool { Date() >= expiresAt }
}

/// Resolves direct `audio/mp4` AAC stream URLs via `VISIONOS` → `IOS` → `ANDROID_VR`
/// fallback chain (preferring caller-supplied itags, default `141` → `140` → `139`),
/// validating `playabilityStatus`, probing the first 16 KiB via `&range=0-16383`,
/// and refreshing `visitorData` on 403.
public final class YTMStreamResolver {
    private let client: InnertubeClient
    private var cache: [String: ResolvedAudioStream] = [:]
    private let maxCacheEntries = 64
    private let lock = NSLock()
    private let probeSession: URLSession

    public init(client: InnertubeClient = InnertubeClient()) {
        self.client = client
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.probeSession = URLSession(configuration: cfg)
    }

    deinit {
        probeSession.invalidateAndCancel()
    }

    private func storeCached(_ stream: ResolvedAudioStream, for videoId: String) {
        lock.lock()
        defer { lock.unlock() }
        // Evict expired entries first
        cache = cache.filter { !$0.value.isExpired }
        // If still over cap, drop earliest expiring entry
        while cache.count >= maxCacheEntries,
              let oldestKey = cache.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
            cache.removeValue(forKey: oldestKey)
        }
        cache[videoId] = stream
    }

    public func resolve(
        videoId: String,
        forceRefresh: Bool = false,
        preferredItags: [Int] = [141, 140, 139]
    ) async -> ResolvedAudioStream? {
        if !forceRefresh {
            lock.lock()
            let cached = cache[videoId]
            lock.unlock()
            if let cached, !cached.isExpired, preferredItags.first == cached.itag || preferredItags == [141, 140, 139] {
                return cached
            }
        }

        let profiles: [InnertubeClient.ClientProfile] = [
            InnertubeClient.visionOS,
            InnertubeClient.iOS,
            InnertubeClient.androidVR
        ]

        // Attempt 1: cached visitorData
        for profile in profiles {
            if let stream = await fetchAndProbe(videoId: videoId, profile: profile, freshVD: forceRefresh, preferredItags: preferredItags) {
                storeCached(stream, for: videoId)
                print("[YTMStreamResolver] Resolved \(videoId) via \(profile.name) itag=\(stream.itag) len=\(stream.contentLength ?? -1)")
                return stream
            }
        }

        // Attempt 2: force fresh visitorData and retry VISIONOS / IOS / ANDROID_VR
        for profile in profiles {
            if let stream = await fetchAndProbe(videoId: videoId, profile: profile, freshVD: true, preferredItags: preferredItags) {
                storeCached(stream, for: videoId)
                print("[YTMStreamResolver] Resolved \(videoId) (fresh VD) via \(profile.name) itag=\(stream.itag)")
                return stream
            }
        }

        print("[YTMStreamResolver] Failed to resolve playable stream for \(videoId)")
        return nil
    }

    public func invalidate(videoId: String) {
        lock.lock()
        cache.removeValue(forKey: videoId)
        lock.unlock()
    }

    private func fetchAndProbe(
        videoId: String,
        profile: InnertubeClient.ClientProfile,
        freshVD: Bool,
        preferredItags: [Int]
    ) async -> ResolvedAudioStream? {
        guard let stream = await fetchStream(videoId: videoId, profile: profile, freshVD: freshVD, preferredItags: preferredItags) else {
            return nil
        }
        if await probe(stream) {
            return stream
        }
        print("[YTMStreamResolver] Probe failed for \(videoId) via \(profile.name), trying next profile...")
        return nil
    }

    private func probe(_ stream: ResolvedAudioStream) async -> Bool {
        let base = stream.url.absoluteString
        guard let rangedURL = URL(string: "\(base)&range=0-16383") else { return false }
        var req = URLRequest(url: rangedURL)
        req.httpMethod = "GET"
        req.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await probeSession.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return false }
            if (200...299).contains(http.statusCode), !data.isEmpty {
                return true
            }
            print("[YTMStreamResolver] Probe HTTP \(http.statusCode) (bytes=\(data.count))")
            return false
        } catch {
            print("[YTMStreamResolver] Probe error: \(error.localizedDescription)")
            return false
        }
    }

    private func fetchStream(
        videoId: String,
        profile: InnertubeClient.ClientProfile,
        freshVD: Bool,
        preferredItags: [Int]
    ) async -> ResolvedAudioStream? {
        let body: [String: Any] = [
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        guard let json = await client.post(
            endpoint: "player",
            body: body,
            profile: profile,
            forceFreshVisitorData: freshVD
        ) else {
            return nil
        }

        // Check playabilityStatus == "OK" (matching eko-main stream.rs)
        let playStatus = (json["playabilityStatus"] as? [String: Any])?["status"] as? String ?? "UNPLAYABLE"
        if playStatus != "OK" {
            let reason = (json["playabilityStatus"] as? [String: Any])?["reason"] as? String ?? "No playable stream"
            print("[YTMStreamResolver] \(profile.name) playabilityStatus=\(playStatus): \(reason)")
            return nil
        }

        guard let streaming = json["streamingData"] as? [String: Any],
              let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] else {
            return nil
        }

        var candidates: [(rank: Int, isDefault: Bool, format: [String: Any], url: URL)] = []

        for fmt in adaptive {
            guard let mime = (fmt["mimeType"] as? String)?.lowercased(),
                  mime.hasPrefix("audio/mp4"),
                  let urlStr = fmt["url"] as? String,
                  !urlStr.isEmpty,
                  let url = URL(string: urlStr) else {
                continue
            }
            let itag = (fmt["itag"] as? Int) ?? 0
            let rank = preferredItags.firstIndex(of: itag) ?? 10
            let isDefault = (fmt["audioTrack"] as? [String: Any])?["audioIsDefault"] as? Bool ?? false
            candidates.append((rank, isDefault, fmt, url))
        }

        guard let best = candidates.sorted(by: { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault && !rhs.isDefault }
            let lb = (lhs.format["averageBitrate"] as? Int) ?? (lhs.format["bitrate"] as? Int) ?? 0
            let rb = (rhs.format["averageBitrate"] as? Int) ?? (rhs.format["bitrate"] as? Int) ?? 0
            return lb > rb
        }).first else {
            return nil
        }

        let expiresIn = (streaming["expiresInSeconds"] as? NSString)?.doubleValue
            ?? (streaming["expiresInSeconds"] as? NSNumber)?.doubleValue
            ?? 18000
        let contentLen = (best.format["contentLength"] as? NSString)?.longLongValue
            ?? (best.format["contentLength"] as? NSNumber)?.int64Value
        let sampleRate = (best.format["audioSampleRate"] as? NSString)?.integerValue
            ?? (best.format["audioSampleRate"] as? NSNumber)?.intValue
        let secondHost = Self.alternateHostURL(from: best.url)

        return ResolvedAudioStream(
            url: best.url,
            secondHostURL: secondHost,
            itag: (best.format["itag"] as? Int) ?? 0,
            mimeType: (best.format["mimeType"] as? String) ?? "audio/mp4",
            contentLength: contentLen,
            bitrate: (best.format["averageBitrate"] as? Int) ?? (best.format["bitrate"] as? Int),
            sampleRate: sampleRate,
            userAgent: profile.userAgent,
            expiresAt: Date().addingTimeInterval(max(300, expiresIn - 300))
        )
    }

    /// Alternate CDN host switcher ported from `eko-main/src-tauri/crates/eko-net/src/ytm/stream.rs`.
    /// Uses `mn=sn-a,sn-b` and `fvip=N` -> `rr{fvip}---{mn[1]}.googlevideo.com`.
    private static func alternateHostURL(from url: URL) -> URL? {
        guard var comp = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = comp.host,
              host.hasSuffix(".googlevideo.com") else {
            return nil
        }

        func param(_ name: String) -> String? {
            if let q = comp.queryItems?.first(where: { $0.name == name })?.value, !q.isEmpty {
                return q
            }
            let segs = comp.path.split(separator: "/").map(String.init)
            if let idx = segs.firstIndex(of: name), idx + 1 < segs.count {
                return segs[idx + 1]
            }
            return nil
        }

        guard let mnRaw = param("mn"), let fvip = param("fvip") else { return nil }
        let decoded = mnRaw.replacingOccurrences(of: "%2C", with: ",").replacingOccurrences(of: "%2c", with: ",")
        let parts = decoded.split(separator: ",")
        guard parts.count >= 2 else { return nil }
        let cluster = String(parts[1])
        guard cluster.hasPrefix("sn-") else { return nil }
        let nextHost = "rr\(fvip)---\(cluster).googlevideo.com"
        guard nextHost != host else { return nil }
        comp.host = nextHost
        return comp.url
    }
}
