import Foundation

/// A cap on the stream a media server may hand to `AVPlayer`.
///
/// `.standard` leaves the server free to pick (single full-screen playback). `.multiView` is the 4-way Multi-View
/// guardrail: four simultaneous hardware decoders on an Apple TV cannot take 4K / high-bitrate / HEVC-10bit
/// streams, so every quadrant asks the server for at most 720p at 4 Mbps video (H.264 HLS).
///
/// The same profile is applied two ways:
/// - **Server side**: `MaxWidth` / `MaxHeight` / `VideoBitrate` / `AudioBitrate` query items on the HLS URL (Emby and
///   Jellyfin both honor them) and, for Jellyfin, a matching `DeviceProfile` in the PlaybackInfo request.
/// - **Client side** (adaptive streams that already offer several variants, e.g. WBRB direct HLS): the app sets
///   `AVPlayerItem.preferredPeakBitRate` and `preferredMaximumResolution` from `peakBitRate` / `maximumResolution`.
public struct PlaybackProfile: Sendable, Equatable, Hashable {
    public let name: String
    public let maxWidth: Int?
    public let maxHeight: Int?
    /// Maximum video bitrate in bits per second.
    public let maxVideoBitrate: Int?
    /// Maximum audio bitrate in bits per second.
    public let maxAudioBitrate: Int?
    public let maxAudioChannels: Int?
    /// When non-nil, only these video codecs may be produced (e.g. `["h264"]`).
    public let videoCodecs: [String]?

    public init(
        name: String,
        maxWidth: Int? = nil,
        maxHeight: Int? = nil,
        maxVideoBitrate: Int? = nil,
        maxAudioBitrate: Int? = nil,
        maxAudioChannels: Int? = nil,
        videoCodecs: [String]? = nil
    ) {
        self.name = name
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.maxVideoBitrate = maxVideoBitrate
        self.maxAudioBitrate = maxAudioBitrate
        self.maxAudioChannels = maxAudioChannels
        self.videoCodecs = videoCodecs
    }

    /// No cap: the server and AVPlayer choose.
    public static let standard = PlaybackProfile(name: "standard")

    /// 4-way Multi-View guardrail: 1280x720 at 4 Mbps video, stereo AAC at 128 kbps, H.264 only.
    public static let multiView = PlaybackProfile(
        name: "multiview",
        maxWidth: 1280,
        maxHeight: 720,
        maxVideoBitrate: 4_000_000,
        maxAudioBitrate: 128_000,
        maxAudioChannels: 2,
        videoCodecs: ["h264"]
    )

    /// `true` when any limit is set.
    public var isConstrained: Bool {
        maxWidth != nil || maxHeight != nil || maxVideoBitrate != nil || maxAudioBitrate != nil
            || maxAudioChannels != nil || videoCodecs != nil
    }

    /// Video plus audio bitrate: the value for `MaxStreamingBitrate` and `AVPlayerItem.preferredPeakBitRate`.
    public var peakBitRate: Int? {
        guard let video = maxVideoBitrate else { return nil }
        return video + (maxAudioBitrate ?? 0)
    }

    /// Largest frame size AVPlayer may select, for `AVPlayerItem.preferredMaximumResolution`.
    public var maximumResolution: (width: Int, height: Int)? {
        guard let height = maxHeight else { return nil }
        let width = maxWidth ?? Int((Double(height) * 16.0 / 9.0).rounded())
        return (width, height)
    }

    /// Server-side transcoding limits as HLS query items (names match Emby and Jellyfin; matching is case-insensitive).
    public var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let maxWidth { items.append(URLQueryItem(name: "MaxWidth", value: String(maxWidth))) }
        if let maxHeight { items.append(URLQueryItem(name: "MaxHeight", value: String(maxHeight))) }
        if let maxVideoBitrate { items.append(URLQueryItem(name: "VideoBitrate", value: String(maxVideoBitrate))) }
        if let maxAudioBitrate { items.append(URLQueryItem(name: "AudioBitrate", value: String(maxAudioBitrate))) }
        if let maxAudioChannels {
            items.append(URLQueryItem(name: "TranscodingMaxAudioChannels", value: String(maxAudioChannels)))
        }
        return items
    }

    /// Returns `url` with this profile's limits set, replacing (not duplicating) any limit the server already put in the
    /// query. A `.standard` profile returns `url` untouched.
    public func applying(to url: URL) -> URL {
        guard isConstrained, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let mine = queryItems
        let names = Set(mine.map { $0.name.lowercased() })
        var items = (components.queryItems ?? []).filter { !names.contains($0.name.lowercased()) }
        if let videoCodecs {
            items.removeAll { $0.name.lowercased() == "videocodec" }
            items.append(URLQueryItem(name: "VideoCodec", value: videoCodecs.joined(separator: ",")))
        }
        items.append(contentsOf: mine)
        components.queryItems = items
        return components.url ?? url
    }
}
