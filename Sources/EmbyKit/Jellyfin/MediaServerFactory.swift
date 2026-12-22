import Foundation

/// Chooses the backend implementation for a connection.
public enum MediaServerFactory {
    /// The `MediaServerProvider` for `connection.kind`: `JellyfinAdapter` for Jellyfin, `EmbyClient` for Emby.
    public static func makeProvider(
        connection: ServerConnection,
        session: AuthSession? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) -> any MediaServerProvider {
        switch connection.kind {
        case .jellyfin: return JellyfinAdapter(connection: connection, session: session, transport: transport)
        case .emby: return EmbyClient(connection: connection, session: session, transport: transport)
        }
    }

    /// The shared Emby-family REST engine for `connection.kind` (what the tvOS app's VOD, EPG and Live TV code drives).
    public static func makeClient(
        connection: ServerConnection,
        session: AuthSession? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) -> EmbyClient {
        EmbyClient(connection: connection, session: session, transport: transport)
    }
}
