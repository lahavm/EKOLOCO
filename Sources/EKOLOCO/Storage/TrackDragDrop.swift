import Foundation
import UniformTypeIdentifiers

/// Encodes a `Track` into a plain-text drag payload and decodes it on drop,
/// allowing tracks from any library view to be dragged into a playlist.
public enum TrackDragDrop {
    private static let prefix = "ekoloco-track:"
    public static let contentType = UTType.plainText

    public static func payload(for track: Track) -> String? {
        guard let data = try? JSONEncoder().encode(track),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return prefix + json
    }

    public static func decode(_ string: String) -> Track? {
        guard string.hasPrefix(prefix) else { return nil }
        let json = String(string.dropFirst(prefix.count))
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Track.self, from: data)
    }

    /// Loads and decodes the first dropped track. Returns `true` when a drag payload is present.
    @discardableResult
    public static func loadTrack(
        from providers: [NSItemProvider],
        completion: @escaping (Track?) -> Void
    ) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(contentType.identifier)
        }) else { return false }

        provider.loadObject(ofClass: NSString.self) { object, _ in
            let string: String?
            if let ns = object as? NSString {
                string = ns as String
            } else if let s = object as? String {
                string = s
            } else {
                string = nil
            }
            let track = string.flatMap(decode)
            DispatchQueue.main.async {
                completion(track)
            }
        }
        return true
    }
}
