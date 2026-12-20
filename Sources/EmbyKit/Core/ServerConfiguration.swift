import Foundation

/// Supported media server backends.
public enum MediaServerKind: String, Codable, Sendable, Equatable, Hashable {
    case emby
    case jellyfin
}

/// Connection metadata for an Emby or Jellyfin server.
public struct ServerConnection: Codable, Sendable, Equatable, Hashable {
    public let baseURL: URL
    public let kind: MediaServerKind
    public let clientName: String
    public let deviceName: String
    public let deviceId: String
    public let appVersion: String

    public init(
        baseURL: URL,
        kind: MediaServerKind = .emby,
        clientName: String = "RightBack TV",
        deviceName: String = "Apple TV",
        deviceId: String = "rightback-tv-default",
        appVersion: String = "1.0.0"
    ) {
        self.baseURL = Self.normalizedBaseURL(baseURL)
        self.kind = kind
        self.clientName = clientName
        self.deviceName = deviceName
        self.deviceId = deviceId
        self.appVersion = appVersion
    }

    /// Standard Emby authorization header string.
    public func authorizationHeader(accessToken: String? = nil) -> String {
        var parts = [
            "MediaBrowser Client=\"" + clientName + "\"",
            "Device=\"" + deviceName + "\"",
            "DeviceId=\"" + deviceId + "\"",
            "Version=\"" + appVersion + "\""
        ]
        if let accessToken, !accessToken.isEmpty {
            parts.append("Token=\"" + accessToken + "\"")
        }
        return parts.joined(separator: ", ")
    }

    private static func normalizedBaseURL(_ url: URL) -> URL {
        var raw = url.absoluteString
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        return URL(string: raw) ?? url
    }
}

/// Authenticated user session token returned by the server.
public struct AuthSession: Codable, Sendable, Equatable, Hashable {
    public let accessToken: String
    public let userId: String
    public let username: String
    public let serverId: String?

    public init(
        accessToken: String,
        userId: String,
        username: String,
        serverId: String? = nil
    ) {
        self.accessToken = accessToken
        self.userId = userId
        self.username = username
        self.serverId = serverId
    }
}

/// Errors thrown by EmbyKit clients.
public enum EmbyClientError: Error, Sendable, Equatable, LocalizedError {
    case invalidURL(String)
    case unauthenticated
    case invalidResponse
    case httpStatus(Int, String?)
    case decodingFailed(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid URL: \(raw)"
        case .unauthenticated:
            return "An authenticated session is required for this request."
        case .invalidResponse:
            return "The server returned an invalid HTTP response."
        case .httpStatus(let code, let body):
            if let body, !body.isEmpty {
                return "Server returned HTTP \(code): \(body)"
            }
            return "Server returned HTTP \(code)."
        case .decodingFailed(let detail):
            return "Failed to decode server response: \(detail)"
        case .networkError(let detail):
            return "Network request failed: \(detail)"
        }
    }
}
