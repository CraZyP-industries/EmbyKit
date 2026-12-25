import Foundation
#if canImport(UIKit) && !os(macOS)
import UIKit
#endif

/// Supported media server backends.
public enum MediaServerKind: String, Codable, Sendable, Equatable, Hashable {
    case emby
    case jellyfin
}

/// Alias matching the historical `ServerConfiguration.swift` filename.
public typealias ServerConfiguration = ServerConnection

/// Stable per-install device identity used in `X-Emby-Authorization` and WebSocket URLs.
public enum DeviceIdentity: Sendable {
    /// `UserDefaults` key for the persisted per-install device id.
    public static let storageKey = "embykit.deviceId"

    /// Returns the persisted device id, generating and storing a UUID on first use.
    public static func persistedDeviceId(
        defaults: UserDefaults = .standard,
        key: String = storageKey
    ) -> String {
        if let existing = defaults.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: key)
        return generated
    }

    /// Generates a new UUID device id without persisting it.
    public static func generateDeviceId() -> String {
        UUID().uuidString
    }

    /// Best-effort human device name (`Living Room`, `Paul's iPhone`, hostname on Linux).
    /// Callers that know a friendlier name (for example `"Living Room Apple TV"`) should pass it explicitly.
    public static func currentDeviceName() -> String {
        #if os(iOS) || os(tvOS) || os(visionOS)
        if let uiName = uiKitDeviceName(), !uiName.isEmpty {
            return uiName
        }
        #elseif os(macOS)
        if let localized = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !localized.isEmpty {
            return localized
        }
        if let name = Host.current().name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        #endif
        return fallbackHostName()
    }

    private static func fallbackHostName() -> String {
        let host = ProcessInfo.processInfo.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        return host.isEmpty ? "EmbyKit Device" : host
    }

    #if os(iOS) || os(tvOS) || os(visionOS)
    /// `UIDevice` is MainActor-isolated in Swift 6; read it only when already on the main thread.
    private static func uiKitDeviceName() -> String? {
        guard Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated {
            let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
    }
    #endif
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

    /// Builds a connection that identifies this install with a persisted UUID `deviceId` and a real device name.
    /// Existing `ServerConnection(...)` defaults (`rightback-tv-default` / `Apple TV`) stay unchanged.
    public static func forCurrentDevice(
        baseURL: URL,
        kind: MediaServerKind = .emby,
        clientName: String = "RightBack TV",
        deviceName: String? = nil,
        deviceId: String? = nil,
        appVersion: String = "1.0.0",
        defaults: UserDefaults = .standard
    ) -> ServerConnection {
        ServerConnection(
            baseURL: baseURL,
            kind: kind,
            clientName: clientName,
            deviceName: deviceName ?? DeviceIdentity.currentDeviceName(),
            deviceId: deviceId ?? DeviceIdentity.persistedDeviceId(defaults: defaults),
            appVersion: appVersion
        )
    }

    /// Returns a copy of this connection with updated device identity fields.
    public func withDeviceIdentity(
        deviceName: String? = nil,
        deviceId: String? = nil,
        appVersion: String? = nil,
        clientName: String? = nil
    ) -> ServerConnection {
        ServerConnection(
            baseURL: baseURL,
            kind: kind,
            clientName: clientName ?? self.clientName,
            deviceName: deviceName ?? self.deviceName,
            deviceId: deviceId ?? self.deviceId,
            appVersion: appVersion ?? self.appVersion
        )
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
