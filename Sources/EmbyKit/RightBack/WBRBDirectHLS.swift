import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Builds authenticated URLs for the WBRB v1.1.1 native HLS endpoint
/// (/emby/RightBack/LiveTv/hls/{channel}/live.m3u8), which skips Emby PlaybackInfo / ffprobe for WBRB virtual channels.
///
/// The server advertises two fields per lineup channel:
/// - HlsPath: /RightBack/LiveTv/hls/wcbs-2/live.m3u8 (relative to the Emby API root, no /emby prefix)
/// - HlsUrl: http://host:9096/emby/RightBack/LiveTv/hls/wcbs-2/live.m3u8 (absolute, includes /emby)
///
/// The playlist requires api_key (or X-Emby-Token); the server rewrites segment URIs to carry it.
public enum WBRBDirectHLS {
    /// Returns the tokenized direct HLS URL, or nil when the channel has no usable HLS fields or no token is available.
    ///
    /// - HlsUrl wins when it points at the same origin (scheme, host, port) as baseURL.
    /// - Otherwise HlsPath is appended to baseURL, adding exactly one /emby segment unless baseURL already ends with it
    ///   or the path already starts with it.
    /// - A foreign-origin HlsUrl is never used with no fallback path, so the token can't leak to another host.
    public static func url(baseURL: URL, hlsPath: String?, hlsUrl: String?, apiKey: String?) -> URL? {
        guard let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty else { return nil }
        let rawURL = hlsUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawPath = hlsPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var resolved: URL?
        if !rawURL.isEmpty, let candidate = URL(string: rawURL), sameOrigin(candidate, baseURL) {
            resolved = candidate
        }
        if resolved == nil, !rawPath.isEmpty {
            if rawPath.lowercased().hasPrefix("http") {
                if let candidate = URL(string: rawPath), sameOrigin(candidate, baseURL) { resolved = candidate }
            } else {
                resolved = url(baseURL: baseURL, relativePath: rawPath)
            }
        }
        guard let resolved else { return nil }
        return appendingAPIKey(apiKey, to: resolved)
    }

    /// Joins a server-relative path onto baseURL with correct /emby handling.
    static func url(baseURL: URL, relativePath: String) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        let parts = relativePath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var path = String(parts[0])
        if !path.hasPrefix("/") { path = "/" + path }

        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") { basePath.removeLast() }
        let baseEndsWithEmby = basePath.lowercased().hasSuffix("/emby")
        let pathStartsWithEmby = path.lowercased() == "/emby" || path.lowercased().hasPrefix("/emby/")

        if baseEndsWithEmby && pathStartsWithEmby {
            path = String(path.dropFirst("/emby".count))
            if path.isEmpty { path = "/" }
        } else if !baseEndsWithEmby && !pathStartsWithEmby {
            path = "/emby" + path
        }
        if let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            path = encoded
        }
        components.percentEncodedPath = basePath + path
        components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
        return components.url
    }

    /// Adds api_key via URLComponents unless a non-empty one is already present (case-insensitive).
    static func appendingAPIKey(_ apiKey: String, to url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = components.queryItems ?? []
        if items.contains(where: { $0.name.lowercased() == "api_key" && !($0.value ?? "").isEmpty }) {
            return url
        }
        items.removeAll { $0.name.lowercased() == "api_key" }
        items.append(URLQueryItem(name: "api_key", value: apiKey))
        components.queryItems = items
        return components.url ?? url
    }

    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let schemeA = a.scheme?.lowercased(), let schemeB = b.scheme?.lowercased(),
              schemeA == schemeB, schemeA == "http" || schemeA == "https",
              let hostA = a.host?.lowercased(), let hostB = b.host?.lowercased(), hostA == hostB else { return false }
        let defaultPort = schemeA == "https" ? 443 : 80
        return (a.port ?? defaultPort) == (b.port ?? defaultPort)
    }
}

/// The few facts about a live HLS media playlist that decide whether AVPlayer can start it.
///
/// A cold WBRB channel answers its first playlist request (after ~3-5 s of ffmpeg start-up) with one or two segments and
/// MEDIA-SEQUENCE 0. AVPlayer logs "Type of playlist can not be determined between Live or Event" (err -15514) for that
/// shape and never becomes ready, so the client waits until the window is unambiguous before handing it to AVPlayer.
public struct HLSPlaylistSnapshot: Sendable, Equatable {
    public let mediaSequence: Int
    public let segmentCount: Int
    public let isEnded: Bool
    public let hasPlaylistType: Bool

    public init(mediaSequence: Int, segmentCount: Int, isEnded: Bool, hasPlaylistType: Bool) {
        self.mediaSequence = mediaSequence
        self.segmentCount = segmentCount
        self.isEnded = isEnded
        self.hasPlaylistType = hasPlaylistType
    }

    /// Parses a media playlist; returns nil when text is not an HLS playlist.
    public static func parse(_ text: String) -> HLSPlaylistSnapshot? {
        guard text.hasPrefix("#EXTM3U") else { return nil }
        var sequence = 0
        var segments = 0
        var ended = false
        var typed = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                sequence = Int(line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count)) ?? 0
            } else if line.hasPrefix("#EXTINF:") {
                segments += 1
            } else if line.hasPrefix("#EXT-X-ENDLIST") {
                ended = true
            } else if line.hasPrefix("#EXT-X-PLAYLIST-TYPE:") {
                typed = true
            }
        }
        return HLSPlaylistSnapshot(mediaSequence: sequence, segmentCount: segments, isEnded: ended, hasPlaylistType: typed)
    }

    /// true when AVPlayer can tell the playlist is live (or finished) and has enough segments to start playing.
    public func isPlayable(minSegments: Int) -> Bool {
        if isEnded || hasPlaylistType { return segmentCount > 0 }
        return mediaSequence > 0 || segmentCount >= minSegments
    }
}

extension EmbyClient {
    /// Maximum time to wait for a cold WBRB channel's HLS window to become playable before falling back to PlaybackInfo.
    public static let directHLSWarmUpTimeout: TimeInterval = 14
    /// Segments (about 2 s each) a cold window needs before AVPlayer can classify it.
    public static let directHLSMinimumSegments = 3

    /// The tokenized WBRB native HLS URL for a channel's advertised HlsPath / HlsUrl, or nil when it can't be built.
    public func directWBRBHLSURL(hlsPath: String?, hlsUrl: String?) -> URL? {
        WBRBDirectHLS.url(baseURL: connection.baseURL, hlsPath: hlsPath, hlsUrl: hlsUrl, apiKey: session?.accessToken)
    }

    /// Polls the direct HLS playlist until AVPlayer can start it (see HLSPlaylistSnapshot) or timeout elapses.
    /// A warm channel answers on the first request in well under a second; a cold one makes this request start the
    /// WBRB stream, so the wait is the same start-up AVPlayer would have paid, minus the failed attempt.
    func awaitPlayableDirectHLS(
        url: URL,
        minSegments: Int = EmbyClient.directHLSMinimumSegments,
        timeout: TimeInterval = EmbyClient.directHLSWarmUpTimeout,
        pollInterval: Duration = .milliseconds(700)
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !Task.isCancelled {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = max(1, min(EmbyClient.liveStreamOpenTimeout, deadline.timeIntervalSinceNow))
            if let token = session?.accessToken {
                request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
            }
            guard let response = try? await transport.send(request), (200..<300).contains(response.statusCode),
                  let text = String(data: response.data, encoding: .utf8),
                  let snapshot = HLSPlaylistSnapshot.parse(text) else { return false }
            if snapshot.isPlayable(minSegments: minSegments) { return true }
            guard Date().addingTimeInterval(0.7) < deadline else { return false }
            do { try await Task.sleep(for: pollInterval) } catch { return false }
        }
        return false
    }

    /// Starts a cold WBRB channel's stream (the first playlist request makes the server spin up ffmpeg, 4 to 15 s) without
    /// playing it, so the real tune a moment later finds a warm playlist and resolves in about 150 ms.
    @discardableResult
    public func warmDirectHLS(hlsPath: String?, hlsUrl: String?, timeout: TimeInterval = 25) async -> Bool {
        guard let url = directWBRBHLSURL(hlsPath: hlsPath, hlsUrl: hlsUrl) else { return false }
        return await awaitPlayableDirectHLS(url: url, minSegments: 1, timeout: timeout)
    }

    /// Resolves a lineup channel, preferring the WBRB v1.1.1 native HLS endpoint when the channel advertises one.
    ///
    /// Direct HLS needs no Emby channel id or PlaybackInfo/ffprobe round trip, which is what cuts tune time on a warm
    /// channel. The playlist is first checked (and a cold channel waited on) so AVPlayer only ever sees a playable window.
    /// When the channel has no HlsPath / HlsUrl (FAST channels, older WBRB servers), when preferDirectHLS is false
    /// (one-shot fallback after a failed direct item), when no token is available, or when the playlist can't be made
    /// playable, this falls through to the Emby PlaybackInfo resolver.
    public func resolveLiveStream(
        lineupStreamURL: URL,
        embyChannelId: String?,
        hlsPath: String?,
        hlsUrl: String?,
        preferDirectHLS: Bool = true,
        profile: PlaybackProfile = .standard
    ) async -> LiveStreamResolution {
        if preferDirectHLS, let direct = directWBRBHLSURL(hlsPath: hlsPath, hlsUrl: hlsUrl) {
            if await awaitPlayableDirectHLS(url: direct) {
                return LiveStreamResolution(url: direct, kind: .wbrbDirectHLS)
            }
        }
        return await resolveLiveStream(lineupStreamURL: lineupStreamURL, embyChannelId: embyChannelId, profile: profile)
    }
}
