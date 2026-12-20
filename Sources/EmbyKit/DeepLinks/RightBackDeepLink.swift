import Foundation

/// Shared deep-link router for `wbrb://` (plugin-native) and `rightbacktv://` (app-native)
/// URLs used by Apple TV Top Shelf, Home Assistant, Apple HomeKit, and Siri Shortcuts.
public enum RightBackDeepLink: Sendable, Equatable, Hashable {
    /// Tune directly to a Live TV channel number (e.g. `4.1`, `2`, `1001`).
    case tune(channelNumber: String)
    /// Play a specific VOD item by Emby/Jellyfin item ID.
    case play(itemId: String)
    /// Open the Live TV guide, optionally filtered to a channel tier.
    case guide(tier: ChannelTier?)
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
        let pathParts = components.path
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        let query = Self.queryDictionary(from: components.queryItems)

        switch scheme {
        case "wbrb":
            if host == "channel", let number = pathParts.first, !number.isEmpty {
                self = .tune(channelNumber: number)
                return
            }
            if host == "channel", let number = query["number"] ?? query["channel"], !number.isEmpty {
                self = .tune(channelNumber: number)
                return
            }
            return nil

        case "rightbacktv":
            switch host {
            case "tune", "channel":
                let number = query["channel"] ?? query["number"] ?? pathParts.first
                guard let number, !number.isEmpty else { return nil }
                self = .tune(channelNumber: number)
                return

            case "play":
                let itemId = query["itemId"] ?? query["itemid"] ?? query["id"] ?? pathParts.first
                guard let itemId, !itemId.isEmpty else { return nil }
                self = .play(itemId: itemId)
                return

            case "guide":
                let tierRaw = (query["tier"] ?? pathParts.first)?.lowercased()
                let tier = tierRaw.flatMap(ChannelTier.init(rawValue:))
                self = .guide(tier: tier)
                return

            case "multiview":
                let raw = query["channels"] ?? pathParts.first ?? ""
                let channels = raw
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                guard !channels.isEmpty else { return nil }
                self = .multiview(channels: Array(channels.prefix(4)))
                return

            case "source":
                let sourceId = query["id"] ?? query["source"] ?? pathParts.first
                guard let sourceId, !sourceId.isEmpty else { return nil }
                self = .source(id: sourceId)
                return

            default:
                return nil
            }

        default:
            return nil
        }
    }

    /// Builds a canonical `rightbacktv://` URL for this deep link.
    public var appURL: URL? {
        var components = URLComponents()
        components.scheme = "rightbacktv"

        switch self {
        case .tune(let channelNumber):
            components.host = "tune"
            components.queryItems = [URLQueryItem(name: "channel", value: channelNumber)]
        case .play(let itemId):
            components.host = "play"
            components.queryItems = [URLQueryItem(name: "itemId", value: itemId)]
        case .guide(let tier):
            components.host = "guide"
            if let tier {
                components.queryItems = [URLQueryItem(name: "tier", value: tier.rawValue)]
            }
        case .multiview(let channels):
            components.host = "multiview"
            components.queryItems = [URLQueryItem(name: "channels", value: channels.joined(separator: ","))]
        case .source(let id):
            components.host = "source"
            components.queryItems = [URLQueryItem(name: "id", value: id)]
        }

        return components.url
    }

    /// Builds a plugin-native `wbrb://channel/<number>` URL when applicable.
    public var wbrbURL: URL? {
        switch self {
        case .tune(let channelNumber):
            var components = URLComponents()
            components.scheme = "wbrb"
            components.host = "channel"
            components.path = "/\(channelNumber)"
            return components.url
        default:
            return nil
        }
    }

    private static func queryDictionary(from items: [URLQueryItem]?) -> [String: String] {
        guard let items else { return [:] }
        var dict: [String: String] = [:]
        for item in items {
            if let value = item.value {
                dict[item.name] = value
                dict[item.name.lowercased()] = value
            }
        }
        return dict
    }
}
