import Foundation

/// Shared deep-link router for `wbrb://` (plugin-native) and `rightbacktv://` (app-native)
/// URLs used by Apple TV Top Shelf, Home Assistant, Apple HomeKit, and Siri Shortcuts.
///
/// Supported routes (scheme, host and tier are case-insensitive; path/query values are percent-decoded):
///
/// | URL | Link |
/// |---|---|
/// | `wbrb://channel/<number>` | `.tune` |
/// | `rightbacktv://tune/<number>` (also `channel/<number>`, `tune?channel=<number>`) | `.tune` |
/// | `rightbacktv://play/<itemId>` (also `play?itemId=<id>`) | `.play` |
/// | `rightbacktv://guide[?tier=locals|wbrb|fast|all]` | `.guide` |
/// | `rightbacktv://health` | `.health` |
/// | `rightbacktv://vod` | `.vod` |
public enum RightBackDeepLink: Sendable, Equatable, Hashable {
    /// Tune directly to a Live TV channel number (e.g. `4.1`, `2`, `1001`).
    case tune(channelNumber: String)
    /// Play a specific VOD item by Emby/Jellyfin item ID.
    case play(itemId: String)
    /// Open the Live TV guide, optionally filtered to a channel tier (`nil` = all channels).
    case guide(tier: ChannelTier?)
    /// Open the Sources & Health tab.
    case health
    /// Open the On Demand library tab.
    case vod
    /// Launch multi-view with up to 4 channel numbers (v1.1+).
    case multiview(channels: [String])
    /// Open a specific WBRB FAST/IPTV proxy source by ID.
    case source(id: String)

    /// Parses either a `wbrb://` or `rightbacktv://` URL into a typed deep link.
    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            return nil
        }

        let host = components.host?.lowercased() ?? ""
        // `URLComponents.path` is already percent-decoded, so an encoded "/" arrives as "/" inside one segment
        // only when read from the encoded path; split the encoded path and decode each segment.
        let pathParts = components.percentEncodedPath
            .split(separator: "/")
            .map { String($0).removingPercentEncoding ?? String($0) }
            .filter { !$0.isEmpty }
        let query = Self.queryDictionary(from: components.queryItems)

        switch scheme {
        case "wbrb":
            guard host == "channel" else { return nil }
            let number = pathParts.first ?? query["number"] ?? query["channel"]
            guard let number, !number.isEmpty else { return nil }
            self = .tune(channelNumber: number)

        case "rightbacktv":
            switch host {
            case "tune", "channel":
                let number = pathParts.first ?? query["channel"] ?? query["number"]
                guard let number, !number.isEmpty else { return nil }
                self = .tune(channelNumber: number)

            case "play":
                let itemId = pathParts.first ?? query["itemid"] ?? query["id"]
                guard let itemId, !itemId.isEmpty else { return nil }
                self = .play(itemId: itemId)

            case "guide":
                let tierRaw = (query["tier"] ?? pathParts.first)?.lowercased()
                switch tierRaw {
                case nil, "", "all":
                    self = .guide(tier: nil)
                case "local", "locals":
                    self = .guide(tier: .local)
                case "wbrb", "virtual":
                    self = .guide(tier: .wbrb)
                case "fast":
                    self = .guide(tier: .fast)
                default:
                    self = .guide(tier: nil)
                }

            case "health", "sources":
                self = .health

            case "vod", "ondemand":
                self = .vod

            case "multiview":
                let raw = query["channels"] ?? pathParts.first ?? ""
                let channels = raw
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                guard !channels.isEmpty else { return nil }
                self = .multiview(channels: Array(channels.prefix(4)))

            case "source":
                let sourceId = pathParts.first ?? query["id"] ?? query["source"]
                guard let sourceId, !sourceId.isEmpty else { return nil }
                self = .source(id: sourceId)

            default:
                return nil
            }

        default:
            return nil
        }
    }

    /// Convenience for string URLs (Home Assistant / Shortcuts payloads).
    public init?(string: String) {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url: url)
    }

    /// Builds a canonical `rightbacktv://` URL for this deep link.
    public var appURL: URL? {
        switch self {
        case .tune(let channelNumber):
            return Self.makeURL(scheme: "rightbacktv", host: "tune", segment: channelNumber)
        case .play(let itemId):
            return Self.makeURL(scheme: "rightbacktv", host: "play", segment: itemId)
        case .guide(let tier):
            var components = URLComponents()
            components.scheme = "rightbacktv"
            components.host = "guide"
            if let tier {
                components.queryItems = [URLQueryItem(name: "tier", value: tier.rawValue)]
            }
            return components.url
        case .health:
            return Self.makeURL(scheme: "rightbacktv", host: "health", segment: nil)
        case .vod:
            return Self.makeURL(scheme: "rightbacktv", host: "vod", segment: nil)
        case .multiview(let channels):
            var components = URLComponents()
            components.scheme = "rightbacktv"
            components.host = "multiview"
            components.queryItems = [URLQueryItem(name: "channels", value: channels.joined(separator: ","))]
            return components.url
        case .source(let id):
            return Self.makeURL(scheme: "rightbacktv", host: "source", segment: id)
        }
    }

    /// Builds a plugin-native `wbrb://channel/<number>` URL when applicable.
    public var wbrbURL: URL? {
        switch self {
        case .tune(let channelNumber):
            return Self.makeURL(scheme: "wbrb", host: "channel", segment: channelNumber)
        default:
            return nil
        }
    }

    private static let segmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()

    private static func makeURL(scheme: String, host: String, segment: String?) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        if let segment {
            guard let encoded = segment.addingPercentEncoding(withAllowedCharacters: segmentAllowed) else { return nil }
            components.percentEncodedPath = "/" + encoded
        }
        return components.url
    }

    private static func queryDictionary(from items: [URLQueryItem]?) -> [String: String] {
        guard let items else { return [:] }
        var dict: [String: String] = [:]
        for item in items {
            if let value = item.value {
                dict[item.name.lowercased()] = value
            }
        }
        return dict
    }
}
