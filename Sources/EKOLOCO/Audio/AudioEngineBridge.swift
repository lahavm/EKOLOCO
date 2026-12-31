import Foundation
import EkoFFI

/// Swift wrapper around the Rust `eko-core` engine exposed via `eko-ffi`.
public final class AudioEngineBridge {
    private let handle: OpaquePointer?

    public init() {
        self.handle = eko_engine_new()
    }

    deinit {
        if let h = handle {
            eko_engine_free(h)
        }
    }

    private static func consumeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr = ptr else { return nil }
        defer { eko_string_free(ptr) }
        return String(cString: ptr)
    }

    public func playFile(path: String) {
        guard let h = handle else { return }
        path.withCString { cstr in
            let res = eko_engine_play_file(h, cstr)
            if let res = res { eko_string_free(res) }
        }
    }

    /// Starts URL playback in `eko-core`. Note: `eko_engine_play_url` returns
    /// the initial `EngineStatus` JSON snapshot (not an error string).
    public func playURL(_ url: String) {
        guard let h = handle else { return }
        url.withCString { cstr in
            let res = eko_engine_play_url(h, cstr)
            if let res = res { eko_string_free(res) }
        }
    }

    public func pause() {
        guard let h = handle else { return }
        eko_engine_pause(h)
    }

    public func resume() {
        guard let h = handle else { return }
        eko_engine_resume(h)
    }

    public func stop() {
        guard let h = handle else { return }
        eko_engine_stop(h)
    }

    public func seek(seconds: Double) {
        guard let h = handle else { return }
        eko_engine_seek(h, max(0, seconds))
    }

    public func setVolume(_ vol: Double) {
        guard let h = handle else { return }
        eko_engine_set_volume(h, max(0.0, min(1.0, vol)))
    }

    public func setDevice(_ name: String?) {
        guard let h = handle else { return }
        let target = name ?? ""
        target.withCString { cstr in
            eko_engine_set_device(h, cstr)
        }
    }

    public func setEQ(enabled: Bool, preamp: Double, gains: [Float]) {
        guard let h = handle else { return }
        var padded = gains
        if padded.count < 10 {
            padded.append(contentsOf: Array(repeating: 0, count: 10 - padded.count))
        }
        padded.withUnsafeBufferPointer { buf in
            eko_engine_set_eq(h, enabled, preamp, buf.baseAddress, buf.count)
        }
    }

    public func setEQMode(parametric: Bool) {
        guard let h = handle else { return }
        eko_engine_set_eq_mode(h, parametric ? 1 : 0)
    }

    public func setReplayGain(db: Float?) {
        guard let h = handle else { return }
        if let db = db {
            eko_engine_set_replaygain(h, true, db)
        } else {
            eko_engine_set_replaygain(h, false, 0)
        }
    }

    public func status() -> EkoEngineStatus? {
        guard let h = handle,
              let raw = Self.consumeString(eko_engine_status_json(h)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(EkoEngineStatus.self, from: data)
    }

    /// Returns 32 log-spaced FFT spectrum band magnitudes in [0.0, 1.0].
    public func spectrumBands() -> [Float] {
        guard let h = handle,
              let raw = Self.consumeString(eko_engine_bands_json(h)),
              let data = raw.data(using: .utf8),
              let bands = try? JSONDecoder().decode([Float].self, from: data) else {
            return Array(repeating: 0, count: 32)
        }
        return bands
    }

    /// Calls `eko-core::signal_path::derive` directly via FFI so Swift matches Rust's exact rules.
    public func deriveSignalPath(input: EkoSealInput) -> EkoSignalPath {
        guard let encoded = try? JSONEncoder().encode(input),
              let jsonStr = String(data: encoded, encoding: .utf8) else {
            return .inactive
        }
        let raw = jsonStr.withCString { cstr in
            Self.consumeString(eko_signal_path_json(cstr))
        }
        guard let rawStr = raw,
              let data = rawStr.data(using: .utf8),
              let path = try? JSONDecoder().decode(EkoSignalPath.self, from: data) else {
            return .inactive
        }
        return path
    }

    public static func listOutputDevices() -> [String] {
        guard let raw = Self.consumeString(eko_list_devices_json()),
              let data = raw.data(using: .utf8),
              let devices = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return devices
    }

    public static func scanMusicFolder(path: String) -> [EkoTrackMetadataDTO] {
        let raw = path.withCString { cstr in
            Self.consumeString(eko_scan_music_folder_json(cstr))
        }
        guard let rawStr = raw,
              let data = rawStr.data(using: .utf8),
              let list = try? JSONDecoder().decode([EkoTrackMetadataDTO].self, from: data) else {
            return []
        }
        return list
    }

    public static func readCoverDataURI(path: String) -> String? {
        path.withCString { cstr in
            Self.consumeString(eko_read_cover_data_uri(cstr))
        }
    }

    @discardableResult
    public static func writeTags(path: String, title: String, artist: String, album: String) -> Bool {
        path.withCString { p in
            title.withCString { t in
                artist.withCString { a in
                    album.withCString { al in
                        eko_write_tags(p, t, a, al) == 0
                    }
                }
            }
        }
    }
}
