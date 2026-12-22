import Foundation

/// A reachable server together with the backend it was classified as.
public struct DetectedMediaServer: Sendable, Equatable {
    public let baseURL: URL
    public let kind: MediaServerKind
    public let info: PublicSystemInfo

    public init(baseURL: URL, kind: MediaServerKind, info: PublicSystemInfo) {
        self.baseURL = baseURL
        self.kind = kind
        self.info = info
    }
}

/// Tells Emby and Jellyfin apart from `GET /System/Info/Public` (Jellyfin: root paths and
/// `ProductName: "Jellyfin Server"`, version 10.x; Emby: `/emby` prefix, version 4.x).
public enum MediaServerDetector {
    /// Classifies a public system info payload.
    ///
    /// 1. `ProductName` containing "jellyfin" is Jellyfin; containing "emby" is Emby.
    /// 2. Otherwise the version decides: Jellyfin is 10.x, Emby is 4.x.
    /// 3. Anything else is treated as Emby (the app's original backend).
    public static func classify(_ info: PublicSystemInfo) -> MediaServerKind {
        if let product = info.productName?.lowercased() {
            if product.contains("jellyfin") { return .jellyfin }
            if product.contains("emby") { return .emby }
        }
        let major = info.version.split(separator: ".").first.flatMap { Int($0) }
        if let major, major >= 10 { return .jellyfin }
        return .emby
    }

    /// Probes `baseURL` and returns the backend it runs.
    ///
    /// - Parameter forcedKind: the user explicitly picked a backend in server setup; it is trusted and only the
    ///   reachability probe (with that backend's path layout) runs.
    /// - Auto-detect tries the root path `/System/Info/Public` first (served by Jellyfin, and by Emby), then Emby's
    ///   `/emby/System/Info/Public`; the first payload that answers is classified.
    public static func detect(
        baseURL: URL,
        forcedKind: MediaServerKind? = nil,
        deviceId: String = "rightback-tv-default",
        timeout: TimeInterval = 5,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) async throws -> DetectedMediaServer {
        func client(_ kind: MediaServerKind) -> EmbyClient {
            EmbyClient(
                connection: ServerConnection(baseURL: baseURL, kind: kind, deviceId: deviceId),
                transport: transport
            )
        }
        if let forcedKind {
            let info = try await client(forcedKind).probePublicSystemInfo(timeout: timeout)
            return DetectedMediaServer(baseURL: baseURL, kind: forcedKind, info: info)
        }
        var firstError: (any Error)?
        for probeKind in [MediaServerKind.jellyfin, .emby] {
            do {
                let info = try await client(probeKind).probePublicSystemInfo(timeout: timeout)
                return DetectedMediaServer(baseURL: baseURL, kind: classify(info), info: info)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        throw firstError ?? EmbyClientError.invalidResponse
    }
}
