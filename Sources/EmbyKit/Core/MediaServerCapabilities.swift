import Foundation

/// What a connected media server can do, independent of backend.
///
/// Emby servers running the We'll Be Right Back plugin report `rightBack`; vanilla Emby and Jellyfin servers never do,
/// so the UI falls back to the server's own Live TV channels.
public struct MediaServerCapabilities: Sendable, Equatable {
    public let kind: MediaServerKind
    public let serverName: String?
    public let version: String?
    /// WBRB plugin capabilities; always `nil` on Jellyfin and on Emby without the plugin.
    public let rightBack: RightBackCapabilities?

    public init(
        kind: MediaServerKind,
        serverName: String? = nil,
        version: String? = nil,
        rightBack: RightBackCapabilities? = nil
    ) {
        self.kind = kind
        self.serverName = serverName
        self.version = version
        self.rightBack = rightBack
    }

    public var hasRightBackPlugin: Bool { rightBack != nil }

    /// Human readable backend name, e.g. "Jellyfin 10.10.3".
    public var displayName: String {
        let product = kind == .jellyfin ? "Jellyfin" : "Emby"
        guard let version, !version.isEmpty else { return product }
        return "\(product) \(version)"
    }
}
