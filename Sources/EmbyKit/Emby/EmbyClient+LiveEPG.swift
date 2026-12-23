import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Multi-hour Live TV schedules (`/emby/LiveTv/Programs`)

extension EmbyClient {
    /// Default number of channel ids per `/LiveTv/Programs` request. Keeps the query string short
    /// even when a lineup has 3,500+ channels (Emby ids are ~7 digits, so 40 ids is ~320 bytes).
    public static let defaultProgramBatchSize = 40

    /// Fetches every program overlapping `startDate...endDate` for `channelIds`, grouped by Emby channel id
    /// and sorted by start time. Requests are batched and run with bounded concurrency.
    public func fetchPrograms(
        channelIds: [String],
        startDate: Date,
        endDate: Date,
        userId: String?
    ) async throws -> [String: [LiveTVProgram]] {
        try await fetchPrograms(
            channelIds: channelIds,
            startDate: startDate,
            endDate: endDate,
            userId: userId,
            batchSize: Self.defaultProgramBatchSize,
            maxConcurrentBatches: 4
        )
    }

    public func fetchPrograms(
        channelIds: [String],
        startDate: Date,
        endDate: Date,
        userId: String?,
        batchSize: Int,
        maxConcurrentBatches: Int
    ) async throws -> [String: [LiveTVProgram]] {
        let resolvedUserId = userId ?? session?.userId
        let batches = Self.programBatches(channelIds: channelIds, batchSize: batchSize)
        guard !batches.isEmpty else { return [:] }
        let concurrency = max(1, maxConcurrentBatches)

        var collected: [LiveTVProgram] = []
        var firstError: (any Error)?
        var successes = 0

        await withTaskGroup(of: Result<[LiveTVProgram], any Error>.self) { group in
            var nextIndex = 0
            while nextIndex < batches.count && nextIndex < concurrency {
                addBatchTask(&group, batch: batches[nextIndex], startDate: startDate, endDate: endDate, userId: resolvedUserId)
                nextIndex += 1
            }
            while let result = await group.next() {
                switch result {
                case .success(let programs):
                    successes += 1
                    collected.append(contentsOf: programs)
                case .failure(let error):
                    if firstError == nil { firstError = error }
                }
                if nextIndex < batches.count {
                    addBatchTask(&group, batch: batches[nextIndex], startDate: startDate, endDate: endDate, userId: resolvedUserId)
                    nextIndex += 1
                }
            }
        }

        // Partial results are still useful for a guide; only fail when every batch failed.
        if successes == 0, let firstError {
            throw firstError
        }
        return Self.groupPrograms(collected)
    }

    private func addBatchTask(
        _ group: inout TaskGroup<Result<[LiveTVProgram], any Error>>,
        batch: [String],
        startDate: Date,
        endDate: Date,
        userId: String?
    ) {
        group.addTask {
            do {
                let programs = try await self.fetchProgramBatch(
                    channelIds: batch,
                    startDate: startDate,
                    endDate: endDate,
                    userId: userId
                )
                return .success(programs)
            } catch {
                return .failure(error)
            }
        }
    }

    /// Splits ids into de-duplicated, order-preserving batches.
    static func programBatches(channelIds: [String], batchSize: Int) -> [[String]] {
        var seen = Set<String>()
        let unique = channelIds.filter { !$0.isEmpty && seen.insert($0).inserted }
        let size = max(1, batchSize)
        return stride(from: 0, to: unique.count, by: size).map {
            Array(unique[$0..<min($0 + size, unique.count)])
        }
    }

    /// Groups by channel id, drops programs without a usable time range, de-duplicates by id, sorts by start.
    static func groupPrograms(_ programs: [LiveTVProgram]) -> [String: [LiveTVProgram]] {
        var grouped: [String: [LiveTVProgram]] = [:]
        var seen = Set<String>()
        for program in programs {
            guard let channelId = program.channelId,
                  let start = program.startDate,
                  let end = program.endDate,
                  end > start,
                  seen.insert(program.id).inserted else { continue }
            grouped[channelId, default: []].append(program)
        }
        for key in grouped.keys {
            grouped[key]?.sort { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        }
        return grouped
    }

    private func fetchProgramBatch(
        channelIds: [String],
        startDate: Date,
        endDate: Date,
        userId: String?
    ) async throws -> [LiveTVProgram] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "ChannelIds", value: channelIds.joined(separator: ",")),
            URLQueryItem(name: "MinEndDate", value: formatter.string(from: startDate)),
            URLQueryItem(name: "MaxStartDate", value: formatter.string(from: endDate)),
            URLQueryItem(name: "SortBy", value: "StartDate"),
            URLQueryItem(name: "Fields", value: "Overview,Genres"),
            URLQueryItem(name: "EnableImages", value: "false"),
            URLQueryItem(name: "EnableUserData", value: "false"),
            URLQueryItem(name: "Limit", value: String(max(200, channelIds.count * 40)))
        ]
        if let userId, !userId.isEmpty {
            queryItems.append(URLQueryItem(name: "UserId", value: userId))
        }
        let request = try makeRequest(path: "/emby/LiveTv/Programs", queryItems: queryItems)
        let response = try await sendAndDecode(ItemsResponse<LiveTVProgram>.self, request: request)
        return response.items
    }

    /// Fetches the complete Emby Live TV channel list (id, name, number) without per-channel
    /// current-program lookups, which is ~5x faster than `fetchLiveTVChannels` on large lineups.
    public func fetchLiveTVChannelIndex(limit: Int = 10_000) async throws -> [LiveTVChannel] {
        let session = try requireSession()
        let request = try makeRequest(
            path: "/emby/LiveTv/Channels",
            queryItems: [
                URLQueryItem(name: "UserId", value: session.userId),
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "AddCurrentProgram", value: "false"),
                // Only id / name / number are used for the lineup->Emby id map: dropping images and user data cuts the
                // payload from ~1.83 MB to ~0.70 MB on a 3,700-channel server.
                URLQueryItem(name: "EnableImages", value: "false"),
                URLQueryItem(name: "EnableUserData", value: "false")
            ]
        )
        let response = try await sendAndDecode(ItemsResponse<LiveTVChannel>.self, request: request)
        return response.items
    }
}

// MARK: - Default user lookup (API-key sessions)

private struct UserStub: Decodable, Sendable {
    struct Policy: Decodable, Sendable {
        let isAdministrator: Bool?
        enum CodingKeys: String, CodingKey { case isAdministrator = "IsAdministrator" }
    }
    let id: String
    let name: String?
    let policy: Policy?
    enum CodingKeys: String, CodingKey { case id = "Id", name = "Name", policy = "Policy" }
}

extension EmbyClient {
    /// For server API keys (which have no user of their own): returns the first administrator's id, or the first user.
    public func fetchDefaultUserId() async throws -> String {
        let request = try makeRequest(path: "/emby/Users")
        let users = try await sendAndDecode([UserStub].self, request: request)
        guard let user = users.first(where: { $0.policy?.isAdministrator == true }) ?? users.first else {
            throw EmbyClientError.invalidResponse
        }
        return user.id
    }
}

// MARK: - Live stream resolution

/// How a live channel should be played by `AVPlayer`.
public struct LiveStreamResolution: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        /// The lineup URL is an HLS playlist hosted by a third party (FAST sources); play it directly.
        case direct
        /// Emby produced a validated HLS master + variant playlist for the channel.
        case embyHLS
        /// Emby HLS was unavailable; raw MPEG-TS from the WBRB plugin with `api_key` appended.
        case transportStreamFallback
        /// WBRB v1.1.1 native HLS (HlsPath / HlsUrl) with api_key: no PlaybackInfo, ffprobe or preflight.
        case wbrbDirectHLS
    }

    public let url: URL
    public let kind: Kind
    public let note: String?
    /// The server-side limits (for example the Multi-View 720p / 4 Mbps cap) baked into `url`. `nil` when the stream is a
    /// third-party URL, WBRB direct HLS or raw MPEG-TS, where only the client-side AVPlayer cap can apply.
    public let appliedProfile: PlaybackProfile?

    /// true when playing the WBRB v1.1.1 native HLS endpoint (as opposed to Emby PlaybackInfo or a third-party URL).
    public var isDirectWBRBHLS: Bool { kind == .wbrbDirectHLS }

    public init(url: URL, kind: Kind, note: String? = nil, appliedProfile: PlaybackProfile? = nil) {
        self.url = url
        self.kind = kind
        self.note = note
        self.appliedProfile = appliedProfile
    }
}

struct PlaybackInfoResponse: Decodable, Sendable {
    struct MediaSource: Decodable, Sendable {
        let id: String
        let path: String?
        let transcodingUrl: String?
        let supportsTranscoding: Bool?
        /// Jellyfin live TV: the opened live stream that the HLS URL must reference.
        let liveStreamId: String?

        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case path = "Path"
            case transcodingUrl = "TranscodingUrl"
            case supportsTranscoding = "SupportsTranscoding"
            case liveStreamId = "LiveStreamId"
        }
    }

    let mediaSources: [MediaSource]
    let playSessionId: String?

    enum CodingKeys: String, CodingKey {
        case mediaSources = "MediaSources"
        case playSessionId = "PlaySessionId"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaSources = try container.decodeIfPresent([MediaSource].self, forKey: .mediaSources) ?? []
        playSessionId = try container.decodeIfPresent(String.self, forKey: .playSessionId)
    }
}

extension EmbyClient {
    /// Resolves a playable URL for a lineup channel.
    ///
    /// - FAST/third-party HLS URLs are returned untouched.
    /// - Streams hosted by this Emby/WBRB server go through Emby `PlaybackInfo` and an HLS master playlist that is
    ///   preflighted (master **and** first variant) so a failing transcode is detected before `AVPlayer` opens it.
    ///   If that fails, the raw WBRB MPEG-TS URL (with `api_key`) is returned with an explanatory note.
    ///
    /// - Parameter profile: transcoding limits for the HLS stream Emby / Jellyfin produces (Multi-View passes
    ///   `.multiView`: 720p at 4 Mbps H.264). Third-party URLs and the raw MPEG-TS fallback cannot be capped.
    public func resolveLiveStream(
        lineupStreamURL: URL,
        embyChannelId: String?,
        profile: PlaybackProfile = .standard
    ) async -> LiveStreamResolution {
        guard isHostedByThisServer(lineupStreamURL) else {
            return LiveStreamResolution(url: lineupStreamURL, kind: .direct)
        }
        let rawURL = appendingAPIKey(to: lineupStreamURL)
        guard let embyChannelId, !embyChannelId.isEmpty, session != nil else {
            return LiveStreamResolution(
                url: rawURL,
                kind: .transportStreamFallback,
                note: "No Emby channel id for this channel; using the raw WBRB stream."
            )
        }
        do {
            let hls = try await validatedHLSURL(channelId: embyChannelId, profile: profile)
            return LiveStreamResolution(url: hls, kind: .embyHLS, appliedProfile: profile.isConstrained ? profile : nil)
        } catch {
            return LiveStreamResolution(
                url: rawURL,
                kind: .transportStreamFallback,
                note: "\(connection.kind == .jellyfin ? "Jellyfin" : "Emby") HLS unavailable (\(error.localizedDescription)); using the raw WBRB stream."
            )
        }
    }

    /// `true` when `url` points at this Emby/WBRB server (WBRB virtual channels), as opposed to a third-party FAST CDN.
    public func isHostedByThisServer(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), let own = connection.baseURL.host?.lowercased() else { return false }
        let ownPort = connection.baseURL.port ?? (connection.baseURL.scheme == "https" ? 443 : 80)
        let port = url.port ?? (url.scheme == "https" ? 443 : 80)
        return host == own && port == ownPort
    }

    func appendingAPIKey(to url: URL) -> URL {
        guard let token = session?.accessToken,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = components.queryItems ?? []
        if !items.contains(where: { $0.name == "api_key" }) {
            items.append(URLQueryItem(name: "api_key", value: token))
        }
        components.queryItems = items
        return components.url ?? url
    }

    private func validatedHLSURL(channelId: String, profile: PlaybackProfile) async throws -> URL {
        let userId = session?.userId
        let infoRequest = try makeLivePlaybackInfoRequest(channelId: channelId, userId: userId, profile: profile)
        let info = try await sendAndDecode(PlaybackInfoResponse.self, request: infoRequest)
        guard let source = info.mediaSources.first else {
            throw EmbyClientError.invalidResponse
        }

        let masterURL: URL
        if let transcoding = source.transcodingUrl, !transcoding.isEmpty,
           let url = absoluteServerURL(forServerPath: transcoding) {
            let hosted = isHostedByThisServer(url) ? appendingAPIKey(to: url) : url
            masterURL = profile.applying(to: hosted)
        } else {
            var query: [URLQueryItem] = [
                URLQueryItem(name: "MediaSourceId", value: source.id),
                URLQueryItem(name: "DeviceId", value: connection.deviceId),
                URLQueryItem(name: "VideoCodec", value: "h264"),
                URLQueryItem(name: "AudioCodec", value: "aac"),
                URLQueryItem(name: "TranscodingMaxAudioChannels", value: "2"),
                URLQueryItem(name: "SegmentContainer", value: "ts"),
                URLQueryItem(name: "MinSegments", value: "1"),
                URLQueryItem(name: "BreakOnNonKeyFrames", value: "true"),
                URLQueryItem(name: "PlaySessionId", value: info.playSessionId ?? UUID().uuidString)
            ]
            if let liveStreamId = source.liveStreamId, !liveStreamId.isEmpty {
                query.append(URLQueryItem(name: "LiveStreamId", value: liveStreamId))
            }
            if let token = session?.accessToken {
                query.append(URLQueryItem(name: "api_key", value: token))
            }
            guard let url = buildURL(path: "/emby/Videos/\(channelId)/master.m3u8", queryItems: query) else {
                throw EmbyClientError.invalidURL("/emby/Videos/\(channelId)/master.m3u8")
            }
            masterURL = profile.applying(to: url)
        }

        let master = try await fetchPlaylist(masterURL)
        guard let variantRef = master.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty && !$0.hasPrefix("#") }),
              let variantURL = URL(string: variantRef, relativeTo: masterURL)?.absoluteURL else {
            return masterURL
        }
        _ = try await fetchPlaylist(variantURL)
        return masterURL
    }

    /// Emby answers a plain GET; Jellyfin only produces a transcoding URL (and opens a live stream) for a POST that carries
    /// a DeviceProfile. Either way a constrained profile also sets `MaxStreamingBitrate`.
    func makeLivePlaybackInfoRequest(channelId: String, userId: String?, profile: PlaybackProfile) throws -> URLRequest {
        var infoQuery: [URLQueryItem] = []
        if let userId { infoQuery.append(URLQueryItem(name: "UserId", value: userId)) }
        if let peak = profile.peakBitRate {
            infoQuery.append(URLQueryItem(name: "MaxStreamingBitrate", value: String(peak)))
        }
        guard connection.kind == .jellyfin else {
            return try makeRequest(path: "/emby/Items/\(channelId)/PlaybackInfo", queryItems: infoQuery,
                                   timeout: EmbyClient.liveStreamOpenTimeout)
        }
        infoQuery.append(URLQueryItem(name: "AutoOpenLiveStream", value: "true"))
        var request = try makeRequest(path: "/emby/Items/\(channelId)/PlaybackInfo", method: "POST", queryItems: infoQuery,
                                      timeout: EmbyClient.liveStreamOpenTimeout)
        let body = JellyfinDeviceProfile.playbackInfoBody(
            userId: userId, profile: profile, autoOpenLiveStream: true, enableDirectPlay: false
        )
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func fetchPlaylist(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = EmbyClient.liveStreamOpenTimeout
        if let token = session?.accessToken {
            request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
        let response = try await transport.send(request)
        let text = String(data: response.data, encoding: .utf8) ?? ""
        guard (200..<300).contains(response.statusCode) else {
            throw EmbyClientError.httpStatus(response.statusCode, String(text.prefix(120)))
        }
        guard text.hasPrefix("#EXTM3U") else {
            throw EmbyClientError.decodingFailed("Response was not an HLS playlist (missing #EXTM3U).")
        }
        return text
    }

    private func absoluteServerURL(forServerPath path: String) -> URL? {
        if path.lowercased().hasPrefix("http") { return URL(string: path) }
        let normalized = path.hasPrefix("/") ? path : "/" + path
        let prefixed: String
        if connection.kind == .jellyfin {
            prefixed = apiPath(normalized)
        } else {
            prefixed = normalized.lowercased().hasPrefix("/emby/") ? normalized : "/emby" + normalized
        }
        guard var components = URLComponents(url: connection.baseURL, resolvingAgainstBaseURL: false) else { return nil }
        let parts = prefixed.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        components.path = (components.path) + String(parts[0])
        components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
        return components.url
    }
}

// MARK: - Lineup <-> Emby channel mapping & EPG row assembly

/// Maps WBRB lineup channels (keyed by channel number) to Emby Live TV channel ids.
public enum EmbyChannelMapper {
    /// Returns `[lineup channel number: Emby channel id]`.
    ///
    /// Matching order: exact (number + name), then a unique number, then a unique name.
    /// (Channel numbers are not unique in Emby; e.g. two different channels can both be "110".)
    public static func map(lineup: [LineupChannel], embyChannels: [LiveTVChannel]) -> [String: String] {
        func norm(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var byNumberName: [String: String] = [:]
        var byNumber: [String: [String]] = [:]
        var byName: [String: [String]] = [:]
        for channel in embyChannels {
            if let number = channel.number {
                byNumberName[norm(number) + "\u{1F}" + norm(channel.name)] = channel.id
                byNumber[norm(number), default: []].append(channel.id)
            }
            byName[norm(channel.name), default: []].append(channel.id)
        }
        var result: [String: String] = [:]
        for channel in lineup {
            if let id = byNumberName[norm(channel.number) + "\u{1F}" + norm(channel.name)] {
                result[channel.number] = id
            } else if let ids = byNumber[norm(channel.number)], ids.count == 1 {
                result[channel.number] = ids[0]
            } else if let ids = byName[norm(channel.name)], ids.count == 1 {
                result[channel.number] = ids[0]
            }
        }
        return result
    }
}

extension EPGProgramSlot {
    /// Creates a slot from an Emby `/LiveTv/Programs` item. Returns `nil` when times are missing/invalid.
    public init?(channelNumber: String, embyProgram program: LiveTVProgram, category: String? = nil) {
        guard let start = program.startDate, let end = program.endDate, end > start else { return nil }
        let genre = program.genres?.first
        self.init(
            id: "emby-\(program.id)",
            channelNumber: channelNumber,
            title: program.name,
            subTitle: program.episodeTitle,
            description: program.overview,
            startDate: start,
            endDate: end,
            category: genre ?? category,
            isLive: program.isLive ?? false,
            isNew: program.isPremiere ?? false
        )
    }
}

extension EPGChannelRow {
    /// Builds a row from real Emby schedule data. Programs outside `window` are dropped, gaps are
    /// left empty (the grid renders them as blank space), and when Emby has nothing for this channel
    /// the lineup's now/next fallback row is returned instead.
    public static func live(
        channel: LineupChannel,
        embyPrograms: [LiveTVProgram],
        window: EPGTimelineWindow
    ) -> EPGChannelRow {
        let slots = embyPrograms
            .compactMap { EPGProgramSlot(channelNumber: channel.number, embyProgram: $0, category: channel.group) }
            .filter { $0.clampedRange(within: window) != nil }
        guard !slots.isEmpty else {
            return EPGChannelRow.from(channel: channel, window: window)
        }
        let merged = overlayingWBRBLivePrograms(channel: channel, onto: slots)
        return EPGChannelRow(channel: channel, programs: merged)
    }
}

/// Picks which lineup channels deserve a real `/LiveTv/Programs` fetch first, so a 3,500+ channel
/// lineup never blasts every id at once and the guide stays responsive.
public enum EPGPriorityPlanner {
    /// Locals and WBRB virtual channels first (all of them), then the first `fastLimit` channels of the
    /// requested tier/source scope, then everything else on demand.
    public static func initialChannels(
        from channels: [LineupChannel],
        fastLimit: Int = 120
    ) -> [LineupChannel] {
        let priority = channels.filter { $0.tier.isWBRBManaged }
        let fast = channels.filter { !$0.tier.isWBRBManaged }.prefix(max(0, fastLimit))
        return priority + fast
    }

    /// A window of `count` channels centred on `index` (used for scroll-driven loading).
    public static func window(around index: Int, in channels: [LineupChannel], count: Int = 40) -> [LineupChannel] {
        guard !channels.isEmpty else { return [] }
        let clamped = min(max(index, 0), channels.count - 1)
        let lower = max(0, clamped - count / 4)
        let upper = min(channels.count, lower + count)
        return Array(channels[lower..<upper])
    }
}
