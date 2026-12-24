import Foundation

/// Request body for `POST /emby/RightBack/OnDemand/Sessions`.
public struct OnDemandSessionRequest: Codable, Sendable, Equatable {
    public var itemId: String
    public var channel: String?
    public var decade: Int?
    public var market: String?
    public var profile: String?
    public var breakSeconds: Int?

    public init(
        itemId: String,
        channel: String? = nil,
        decade: Int? = nil,
        market: String? = nil,
        profile: String? = nil,
        breakSeconds: Int? = nil
    ) {
        self.itemId = itemId
        self.channel = channel
        self.decade = decade
        self.market = market
        self.profile = profile
        self.breakSeconds = breakSeconds
    }

    enum CodingKeys: String, CodingKey {
        case itemId = "ItemId"
        case channel = "Channel"
        case decade = "Decade"
        case market = "Market"
        case profile = "Profile"
        case breakSeconds = "BreakSeconds"
    }
}

/// Response from `POST /emby/RightBack/OnDemand/Sessions` (`OnDemandSessionCreateResponse` on the server).
public struct OnDemandSessionResponse: Codable, Sendable, Equatable {
    public let sessionId: String
    public let itemId: String
    public let title: String
    public let plannedDurationSeconds: Double
    public let breakCount: Int
    public let isInfiniteStream: Bool
    public let pauseAllowed: Bool
    public let streamPath: String
    public let hlsPath: String
    public let m3uPath: String
    public let statusPath: String
    public let stopPath: String

    public init(
        sessionId: String,
        itemId: String,
        title: String,
        plannedDurationSeconds: Double,
        breakCount: Int,
        isInfiniteStream: Bool = true,
        pauseAllowed: Bool = true,
        streamPath: String,
        hlsPath: String,
        m3uPath: String,
        statusPath: String,
        stopPath: String
    ) {
        self.sessionId = sessionId
        self.itemId = itemId
        self.title = title
        self.plannedDurationSeconds = plannedDurationSeconds
        self.breakCount = breakCount
        self.isInfiniteStream = isInfiniteStream
        self.pauseAllowed = pauseAllowed
        self.streamPath = streamPath
        self.hlsPath = hlsPath
        self.m3uPath = m3uPath
        self.statusPath = statusPath
        self.stopPath = stopPath
    }

    enum CodingKeys: String, CodingKey {
        case sessionId = "SessionId"
        case itemId = "ItemId"
        case title = "Title"
        case plannedDurationSeconds = "PlannedDurationSeconds"
        case breakCount = "BreakCount"
        case isInfiniteStream = "IsInfiniteStream"
        case pauseAllowed = "PauseAllowed"
        case streamPath = "StreamPath"
        case hlsPath = "HlsPath"
        case m3uPath = "M3uPath"
        case statusPath = "StatusPath"
        case stopPath = "StopPath"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId) ?? ""
        self.itemId = try c.decodeIfPresent(String.self, forKey: .itemId) ?? ""
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.plannedDurationSeconds = try Self.decodeFlexibleDouble(c, forKey: .plannedDurationSeconds) ?? 0
        self.breakCount = try c.decodeIfPresent(Int.self, forKey: .breakCount) ?? 0
        self.isInfiniteStream = try c.decodeIfPresent(Bool.self, forKey: .isInfiniteStream) ?? true
        self.pauseAllowed = try c.decodeIfPresent(Bool.self, forKey: .pauseAllowed) ?? true
        self.streamPath = try c.decodeIfPresent(String.self, forKey: .streamPath) ?? ""
        self.hlsPath = try c.decodeIfPresent(String.self, forKey: .hlsPath) ?? ""
        self.m3uPath = try c.decodeIfPresent(String.self, forKey: .m3uPath) ?? ""
        self.statusPath = try c.decodeIfPresent(String.self, forKey: .statusPath) ?? ""
        self.stopPath = try c.decodeIfPresent(String.self, forKey: .stopPath) ?? ""
    }

    /// Resolves `hlsPath` against the server base URL, inserting `/emby` when needed and attaching `api_key`.
    public func resolvedHlsURL(baseURL: URL, apiKey: String? = nil) -> URL? {
        OnDemandURL.resolved(path: hlsPath, fallback: OnDemandURL.hlsPath(sessionId: sessionId), baseURL: baseURL, apiKey: apiKey)
    }

    /// Resolves `streamPath` against the server base URL, inserting `/emby` when needed and attaching `api_key`.
    public func resolvedStreamURL(baseURL: URL, apiKey: String? = nil) -> URL? {
        OnDemandURL.resolved(path: streamPath, fallback: OnDemandURL.streamPath(sessionId: sessionId), baseURL: baseURL, apiKey: apiKey)
    }

    /// Resolves `m3uPath` against the server base URL, inserting `/emby` when needed and attaching `api_key`.
    public func resolvedM3uURL(baseURL: URL, apiKey: String? = nil) -> URL? {
        OnDemandURL.resolved(path: m3uPath, fallback: OnDemandURL.m3uPath(sessionId: sessionId), baseURL: baseURL, apiKey: apiKey)
    }

    /// Resolves `statusPath` against the server base URL.
    public func resolvedStatusURL(baseURL: URL, apiKey: String? = nil) -> URL? {
        OnDemandURL.resolved(path: statusPath, fallback: OnDemandURL.statusPath(sessionId: sessionId), baseURL: baseURL, apiKey: apiKey)
    }

    /// Resolves `stopPath` against the server base URL.
    public func resolvedStopURL(baseURL: URL, apiKey: String? = nil) -> URL? {
        OnDemandURL.resolved(path: stopPath, fallback: OnDemandURL.stopPath(sessionId: sessionId), baseURL: baseURL, apiKey: apiKey)
    }

    static func decodeFlexibleDouble(_ c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> Double? {
        if let value = try? c.decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        return nil
    }
}

/// Server DTO name for `OnDemandSessionResponse`.
public typealias OnDemandSessionCreateResponse = OnDemandSessionResponse

/// Response from `GET /emby/RightBack/OnDemand/{SessionId}` (`OnDemandSessionStatusResponse` on the server).
public struct OnDemandSessionStatus: Codable, Sendable, Equatable {
    public let sessionId: String
    public let itemId: String
    public let title: String
    public let currentSlice: String
    public let positionSeconds: Double
    public let remainingSeconds: Double
    public let plannedDurationSeconds: Double
    public let ended: Bool
    public let pauseAllowed: Bool
    public let isInfiniteStream: Bool

    public init(
        sessionId: String,
        itemId: String,
        title: String,
        currentSlice: String,
        positionSeconds: Double,
        remainingSeconds: Double,
        plannedDurationSeconds: Double,
        ended: Bool,
        pauseAllowed: Bool = true,
        isInfiniteStream: Bool = true
    ) {
        self.sessionId = sessionId
        self.itemId = itemId
        self.title = title
        self.currentSlice = currentSlice
        self.positionSeconds = positionSeconds
        self.remainingSeconds = remainingSeconds
        self.plannedDurationSeconds = plannedDurationSeconds
        self.ended = ended
        self.pauseAllowed = pauseAllowed
        self.isInfiniteStream = isInfiniteStream
    }

    enum CodingKeys: String, CodingKey {
        case sessionId = "SessionId"
        case itemId = "ItemId"
        case title = "Title"
        case currentSlice = "CurrentSlice"
        case positionSeconds = "PositionSeconds"
        case remainingSeconds = "RemainingSeconds"
        case plannedDurationSeconds = "PlannedDurationSeconds"
        case ended = "Ended"
        case pauseAllowed = "PauseAllowed"
        case isInfiniteStream = "IsInfiniteStream"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId) ?? ""
        self.itemId = try c.decodeIfPresent(String.self, forKey: .itemId) ?? ""
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.currentSlice = try c.decodeIfPresent(String.self, forKey: .currentSlice) ?? ""
        self.positionSeconds = try Self.decodeFlexibleDouble(c, forKey: .positionSeconds) ?? 0
        self.remainingSeconds = try Self.decodeFlexibleDouble(c, forKey: .remainingSeconds) ?? 0
        self.plannedDurationSeconds = try Self.decodeFlexibleDouble(c, forKey: .plannedDurationSeconds) ?? 0
        self.ended = try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        self.pauseAllowed = try c.decodeIfPresent(Bool.self, forKey: .pauseAllowed) ?? true
        self.isInfiniteStream = try c.decodeIfPresent(Bool.self, forKey: .isInfiniteStream) ?? true
    }

    static func decodeFlexibleDouble(_ c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> Double? {
        if let value = try? c.decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        return nil
    }
}

/// Server DTO name for `OnDemandSessionStatus`.
public typealias OnDemandSessionStatusResponse = OnDemandSessionStatus

/// Builds authenticated on-demand playback URLs from server-relative WBRB paths.
enum OnDemandURL {
    static func sessionsPath() -> String { "/emby/RightBack/OnDemand/Sessions" }

    static func statusPath(sessionId: String) -> String {
        "/RightBack/OnDemand/\(encode(sessionId))"
    }

    static func streamPath(sessionId: String) -> String {
        "/RightBack/OnDemand/\(encode(sessionId))/stream"
    }

    static func hlsPath(sessionId: String) -> String {
        "/RightBack/OnDemand/\(encode(sessionId))/live.m3u8"
    }

    static func m3uPath(sessionId: String) -> String {
        "/RightBack/OnDemand/\(encode(sessionId))/channels.m3u"
    }

    static func stopPath(sessionId: String) -> String {
        "/RightBack/OnDemand/\(encode(sessionId))/Stop"
    }

    static func encode(_ sessionId: String) -> String {
        sessionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sessionId
    }

    /// Resolves a relative or absolute on-demand path against `baseURL`.
    /// Inserts exactly one `/emby` prefix when the server returns `/RightBack/...`, never `/emby/emby`.
    /// Attaches `api_key` when provided. Foreign-origin absolute URLs are rejected so the token cannot leak.
    static func resolved(path: String, fallback: String, baseURL: URL, apiKey: String?) -> URL? {
        let raw = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = raw.isEmpty ? fallback : raw
        guard !chosen.isEmpty else { return nil }

        let resolved: URL?
        if chosen.lowercased().hasPrefix("http") {
            guard let candidate = URL(string: chosen), WBRBDirectHLS.sameOrigin(candidate, baseURL) else {
                return nil
            }
            resolved = ensureEmbyPrefix(candidate, baseURL: baseURL)
        } else {
            resolved = WBRBDirectHLS.url(baseURL: baseURL, relativePath: chosen)
        }
        guard let resolved else { return nil }
        guard let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty else {
            return resolved
        }
        return WBRBDirectHLS.appendingAPIKey(apiKey, to: resolved)
    }

    /// If an absolute same-origin URL omitted `/emby` while the path is a WBRB route, rebuild it through the relative joiner.
    private static func ensureEmbyPrefix(_ url: URL, baseURL: URL) -> URL? {
        let path = url.path
        let lowered = path.lowercased()
        if lowered == "/emby" || lowered.hasPrefix("/emby/") {
            return url
        }
        if lowered.hasPrefix("/rightback/") {
            var relative = path
            if let query = url.query, !query.isEmpty {
                relative += "?\(query)"
            }
            return WBRBDirectHLS.url(baseURL: baseURL, relativePath: relative)
        }
        return url
    }
}
