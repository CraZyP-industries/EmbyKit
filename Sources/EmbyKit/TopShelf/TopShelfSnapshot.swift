import Foundation

/// A live-TV card in the Top Shelf "Locals & WBRB Channels" section.
public struct TopShelfChannelItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "ch-\(channelNumber)" }

    public let channelNumber: String
    public let channelName: String
    public let tier: ChannelTier
    public let programTitle: String?
    /// Episode title / program subtitle.
    public let subtitle: String?
    /// Public artwork or channel-logo URL. Never contains credentials (see `TopShelfSnapshot.sanitizedArtworkURL`).
    public let artworkURL: String?
    public let progressPercent: Double?
    /// `wbrb://channel/<number>`
    public let deepLink: String

    public init(
        channelNumber: String,
        channelName: String,
        tier: ChannelTier,
        programTitle: String? = nil,
        subtitle: String? = nil,
        artworkURL: String? = nil,
        progressPercent: Double? = nil,
        deepLink: String? = nil
    ) {
        self.channelNumber = channelNumber
        self.channelName = channelName
        self.tier = tier
        self.programTitle = programTitle
        self.subtitle = subtitle
        self.artworkURL = TopShelfSnapshot.sanitizedArtworkURL(artworkURL)
        self.progressPercent = progressPercent
        self.deepLink = deepLink
            ?? RightBackDeepLink.tune(channelNumber: channelNumber).wbrbURL?.absoluteString
            ?? "wbrb://channel/\(channelNumber)"
    }

    /// Card title, e.g. `2 · WCBS 2 (CBS)`.
    public var displayTitle: String { "\(channelNumber) · \(channelName)" }
}

/// A "Continue Watching" poster card.
public struct TopShelfMediaItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { "vod-\(itemId)" }

    public let itemId: String
    public let title: String
    /// Series / episode subtitle, e.g. `Severance · S2E4`.
    public let subtitle: String?
    /// 0...100
    public let progressPercent: Double
    public let artworkURL: String?
    /// `rightbacktv://play/<itemId>`
    public let deepLink: String

    public init(
        itemId: String,
        title: String,
        subtitle: String? = nil,
        progressPercent: Double = 0,
        artworkURL: String? = nil,
        deepLink: String? = nil
    ) {
        self.itemId = itemId
        self.title = title
        self.subtitle = subtitle
        self.progressPercent = min(max(progressPercent, 0), 100)
        self.artworkURL = TopShelfSnapshot.sanitizedArtworkURL(artworkURL)
        self.deepLink = deepLink
            ?? RightBackDeepLink.play(itemId: itemId).appURL?.absoluteString
            ?? "rightbacktv://play/\(itemId)"
    }

    /// Builds a card from an Emby item (Continue Watching row).
    public init(item: BaseItemDto, artworkURL: URL?) {
        var subtitleParts: [String] = []
        if let series = item.seriesName { subtitleParts.append(series) }
        if let season = item.parentIndexNumber, let episode = item.indexNumber {
            subtitleParts.append("S\(season)E\(episode)")
        } else if let year = item.productionYear, item.seriesName == nil {
            subtitleParts.append(String(year))
        }
        self.init(
            itemId: item.id,
            title: item.name,
            subtitle: subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · "),
            progressPercent: item.resumeProgress * 100,
            artworkURL: artworkURL?.absoluteString
        )
    }
}

/// Zero-dependency snapshot shared between the app and the Top Shelf extension via the App Group container.
public struct TopShelfSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public let version: Int
    public let generatedAt: Date
    /// `true` when this is the built-in Demo Mode content.
    public let isDemo: Bool
    public let liveChannels: [TopShelfChannelItem]
    public let continueWatching: [TopShelfMediaItem]

    public init(
        generatedAt: Date = Date(),
        isDemo: Bool = false,
        liveChannels: [TopShelfChannelItem],
        continueWatching: [TopShelfMediaItem],
        version: Int = TopShelfSnapshot.currentVersion
    ) {
        self.version = version
        self.generatedAt = generatedAt
        self.isDemo = isDemo
        self.liveChannels = liveChannels
        self.continueWatching = continueWatching
    }

    public var isEmpty: Bool { liveChannels.isEmpty && continueWatching.isEmpty }

    /// Whether the snapshot is younger than `maxAge` seconds (default 6 hours).
    public func isFresh(now: Date = Date(), maxAge: TimeInterval = 6 * 3600) -> Bool {
        let age = now.timeIntervalSince(generatedAt)
        return age >= -60 && age <= maxAge
    }

    /// Drops URLs that carry credentials; Top Shelf artwork must be loadable without a token.
    public static func sanitizedArtworkURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, let components = URLComponents(string: raw) else { return nil }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let sensitive: Set<String> = ["api_key", "apikey", "x-emby-token", "token", "accesstoken", "x-plex-token"]
        if components.user != nil || components.password != nil { return nil }
        if components.queryItems?.contains(where: { sensitive.contains($0.name.lowercased()) }) == true { return nil }
        return raw
    }

    // MARK: Builders

    /// Builds the live section from the WBRB Top Shelf feed (verified against WBRB v1.1.0.0).
    public static func channelItems(from response: TopShelfResponse, lineup: [LineupChannel] = []) -> [TopShelfChannelItem] {
        let lineupByNumber = Dictionary(lineup.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        return response.items.map { item in
            let match = lineupByNumber[item.channelNumber]
            let tier: ChannelTier = match?.tier
                ?? (item.isLocal ? .local : (item.isWbrbVirtual ? .custom : .fast))
            return TopShelfChannelItem(
                channelNumber: item.channelNumber,
                channelName: item.channelName,
                tier: tier,
                programTitle: item.programTitle,
                subtitle: item.programSubTitle,
                artworkURL: item.artworkUrl ?? item.logoUrl ?? match?.logoUrl,
                progressPercent: item.progressPercent,
                deepLink: item.deepLink.isEmpty ? nil : item.deepLink
            )
        }
    }

    /// Builds the live section from the lineup: Locals first, then Cable, then Custom (WBRB virtual), then the first FAST channels.
    public static func channelItems(from lineup: [LineupChannel], limit: Int = 12) -> [TopShelfChannelItem] {
        let ordered = lineup.filter { $0.tier == .local }
            + lineup.filter { $0.tier == .cable }
            + lineup.filter { $0.tier == .custom }
            + lineup.filter { $0.tier == .fast }
        return ordered.prefix(limit).map { channel in
            TopShelfChannelItem(
                channelNumber: channel.number,
                channelName: channel.name,
                tier: channel.tier,
                programTitle: channel.currentProgram?.title,
                subtitle: channel.currentProgram?.subTitle,
                artworkURL: channel.logoUrl,
                progressPercent: channel.currentProgram?.progressPercent
            )
        }
    }

    /// Built-in Demo Mode content so Top Shelf is never empty on first install.
    public static func demo(now: Date = Date()) -> TopShelfSnapshot {
        TopShelfSnapshot(
            generatedAt: now,
            isDemo: true,
            liveChannels: [
                TopShelfChannelItem(channelNumber: "2", channelName: "WCBS 2 (CBS)", tier: .local, programTitle: "Evening News", subtitle: "Demo Mode", progressPercent: 40),
                TopShelfChannelItem(channelNumber: "4", channelName: "WNBC 4 (NBC)", tier: .local, programTitle: "Prime Time Drama", subtitle: "Demo Mode", progressPercent: 55),
                TopShelfChannelItem(channelNumber: "7", channelName: "WABC 7 (ABC)", tier: .local, programTitle: "Late Show", subtitle: "Demo Mode", progressPercent: 20),
                TopShelfChannelItem(channelNumber: "101", channelName: "WBRB Classic TV", tier: .custom, programTitle: "Classic Sitcom Marathon", subtitle: "Demo Mode", progressPercent: 70),
                TopShelfChannelItem(channelNumber: "102", channelName: "WBRB Movie Night", tier: .custom, programTitle: "Feature Presentation", subtitle: "Demo Mode", progressPercent: 30)
            ],
            continueWatching: [
                TopShelfMediaItem(itemId: "demo-movie-1", title: "Demo Feature", subtitle: "Resume · Demo Mode", progressPercent: 42),
                TopShelfMediaItem(itemId: "demo-episode-1", title: "Pilot", subtitle: "Demo Series · S1E1", progressPercent: 15)
            ]
        )
    }
}

/// Reads and writes the `TopShelfSnapshot` as JSON in a shared directory (the App Group container in production).
public struct TopShelfSnapshotStore: Sendable {
    public static let fileName = "topshelf-snapshot.json"

    public let directory: URL

    /// Test / custom-location initializer.
    public init(directory: URL) {
        self.directory = directory
    }

    /// Resolves the App Group container; returns `nil` when the group is unavailable (missing entitlement).
    /// App Groups are an Apple platform feature, so this initializer always returns `nil` on Linux.
    public init?(appGroupIdentifier: String) {
        #if os(iOS) || os(tvOS) || os(macOS) || os(watchOS) || os(visionOS)
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) else {
            return nil
        }
        self.directory = container.appendingPathComponent("Library/Application Support/RightBackTV", isDirectory: true)
        #else
        _ = appGroupIdentifier
        return nil
        #endif
    }

    public var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public func save(_ snapshot: TopShelfSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }

    public func load() -> TopShelfSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TopShelfSnapshot.self, from: data)
    }

    /// The stored snapshot when it exists, is non-empty, and is fresh.
    public func loadFresh(now: Date = Date(), maxAge: TimeInterval = 6 * 3600) -> TopShelfSnapshot? {
        guard let snapshot = load(), !snapshot.isEmpty, snapshot.isFresh(now: now, maxAge: maxAge) else { return nil }
        return snapshot
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
