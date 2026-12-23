import Foundation

/// A single scheduled program entry inside an EPG channel row.
public struct EPGProgramSlot: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let channelNumber: String
    public let title: String
    public let subTitle: String?
    public let description: String?
    public let startDate: Date
    public let endDate: Date
    public let category: String?
    public let isLive: Bool
    public let isNew: Bool

    public init(
        id: String? = nil,
        channelNumber: String,
        title: String,
        subTitle: String? = nil,
        description: String? = nil,
        startDate: Date,
        endDate: Date,
        category: String? = nil,
        isLive: Bool = true,
        isNew: Bool = false
    ) {
        self.id = id ?? "\(channelNumber)-\(Int(startDate.timeIntervalSince1970))-\(title)"
        self.channelNumber = channelNumber
        self.title = title
        self.subTitle = subTitle
        self.description = description
        self.startDate = startDate
        self.endDate = endDate
        self.category = category
        self.isLive = isLive
        self.isNew = isNew
    }

    /// Creates an `EPGProgramSlot` from a `LineupProgram` embedded in `LineupChannel`.
    public init(
        channelNumber: String,
        program: LineupProgram,
        category: String? = nil,
        isLive: Bool = true,
        isNew: Bool = false
    ) {
        self.init(
            channelNumber: channelNumber,
            title: program.title,
            subTitle: program.subTitle,
            description: program.description,
            startDate: program.startUtc,
            endDate: program.endUtc,
            category: category,
            isLive: isLive,
            isNew: isNew
        )
    }

    /// Duration of this program in minutes (always >= 0).
    public var durationMinutes: Double {
        max(0, endDate.timeIntervalSince(startDate) / 60.0)
    }

    /// Fractional playback progress at a given timestamp, clamped to `0.0...1.0`.
    public func progress(at date: Date) -> Double {
        let total = endDate.timeIntervalSince(startDate)
        guard total > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(startDate)
        return min(max(elapsed / total, 0.0), 1.0)
    }

    /// Whether the program is currently airing at `date`.
    public func isAiring(at date: Date) -> Bool {
        date >= startDate && date < endDate
    }

    /// Clamps this program's air window to the visible `EPGTimelineWindow`.
    /// Returns `nil` when the slot does not overlap the window at all.
    public func clampedRange(within window: EPGTimelineWindow) -> Range<Date>? {
        let lower = max(startDate, window.startDate)
        let upper = min(endDate, window.endDate)
        guard lower < upper else { return nil }
        return lower..<upper
    }
}

/// Defines the visible time range and 30-minute slot geometry for the EPG grid.
public struct EPGTimelineWindow: Codable, Sendable, Equatable {
    public let startDate: Date
    public let endDate: Date
    public let slotIntervalMinutes: Int

    public init(startDate: Date, endDate: Date, slotIntervalMinutes: Int = 30) {
        let safeInterval = max(5, slotIntervalMinutes)
        self.startDate = startDate
        self.endDate = max(endDate, startDate.addingTimeInterval(TimeInterval(safeInterval * 60)))
        self.slotIntervalMinutes = safeInterval
    }

    /// Builds a standard guide window floored to the nearest `slotIntervalMinutes` boundary
    /// before or at `now`, spanning `hours` hours forward.
    public static func standard(
        around now: Date = Date(),
        hours: Int = 4,
        slotIntervalMinutes: Int = 30
    ) -> EPGTimelineWindow {
        let safeInterval = max(5, slotIntervalMinutes)
        let intervalSeconds = TimeInterval(safeInterval * 60)
        let flooredSeconds = floor(now.timeIntervalSince1970 / intervalSeconds) * intervalSeconds
        let start = Date(timeIntervalSince1970: flooredSeconds)
        let end = start.addingTimeInterval(TimeInterval(max(1, hours) * 3600))
        return EPGTimelineWindow(startDate: start, endDate: end, slotIntervalMinutes: safeInterval)
    }

    /// Total duration of the window in seconds (always > 0).
    public var totalDuration: TimeInterval {
        max(1, endDate.timeIntervalSince(startDate))
    }

    /// Total duration of the window in minutes.
    public var totalMinutes: Double {
        totalDuration / 60.0
    }

    /// Discrete header timestamps spaced by `slotIntervalMinutes` across `startDate..<endDate`.
    public var timeSlots: [Date] {
        var slots: [Date] = []
        let step = TimeInterval(slotIntervalMinutes * 60)
        var cursor = startDate
        while cursor < endDate {
            slots.append(cursor)
            cursor = cursor.addingTimeInterval(step)
        }
        return slots
    }

    /// Returns the normalized `0.0...1.0` horizontal offset for `date` within this window.
    public func fractionOffset(for date: Date) -> Double {
        let delta = date.timeIntervalSince(startDate)
        return min(max(delta / totalDuration, 0.0), 1.0)
    }

    /// Normalized leading offset (`0.0...1.0`) of a clamped program slot.
    public func leadingFraction(for slot: EPGProgramSlot) -> Double {
        guard let clamped = slot.clampedRange(within: self) else { return 0 }
        return fractionOffset(for: clamped.lowerBound)
    }

    /// Normalized width fraction (`0.0...1.0`) of a clamped program slot.
    public func widthFraction(for slot: EPGProgramSlot) -> Double {
        guard let clamped = slot.clampedRange(within: self) else { return 0 }
        return clamped.upperBound.timeIntervalSince(clamped.lowerBound) / totalDuration
    }
}

/// A single channel row in the EPG grid, pairing channel metadata with sorted program slots.
public struct EPGChannelRow: Codable, Sendable, Equatable, Identifiable {
    public var id: String { channel.id }

    public let channel: LineupChannel
    public let programs: [EPGProgramSlot]

    public init(channel: LineupChannel, programs: [EPGProgramSlot]) {
        self.channel = channel
        self.programs = programs.sorted { $0.startDate < $1.startDate }
    }

    /// Returns the program airing at `date`, or `nil` if none covers `date`.
    public func currentProgram(at date: Date = Date()) -> EPGProgramSlot? {
        programs.first { $0.isAiring(at: date) }
    }

    /// Returns the first program starting at or after the current program ends (or after `date`).
    public func nextProgram(at date: Date = Date()) -> EPGProgramSlot? {
        if let current = currentProgram(at: date) {
            return programs.first { $0.startDate >= current.endDate && $0.id != current.id }
        }
        return programs.first { $0.startDate > date }
    }

    /// Programs that overlap `window`, sorted chronologically.
    public func visiblePrograms(in window: EPGTimelineWindow) -> [EPGProgramSlot] {
        programs.filter { $0.clampedRange(within: window) != nil }
    }

    /// Synthesizes an `EPGChannelRow` from a `LineupChannel`'s `currentProgram` and `nextProgram`
    /// when a full multi-hour XMLTV schedule has not yet been fetched.
    public static func from(channel: LineupChannel, window: EPGTimelineWindow) -> EPGChannelRow {
        var slots: [EPGProgramSlot] = []
        if let current = channel.currentProgram {
            slots.append(EPGProgramSlot(channelNumber: channel.number, program: current, category: channel.group))
        }
        if let next = channel.nextProgram {
            slots.append(EPGProgramSlot(channelNumber: channel.number, program: next, category: channel.group))
        }
        if slots.isEmpty {
            slots.append(
                EPGProgramSlot(
                    channelNumber: channel.number,
                    title: channel.name,
                    subTitle: channel.sourceName ?? channel.tier.displayName,
                    description: "Live broadcast on channel \(channel.number).",
                    startDate: window.startDate,
                    endDate: window.endDate,
                    category: channel.group,
                    isLive: true
                )
            )
        } else if let lastEnd = slots.last?.endDate, lastEnd < window.endDate {
            slots.append(
                EPGProgramSlot(
                    channelNumber: channel.number,
                    title: "\(channel.name) Programming",
                    subTitle: "Scheduled Broadcast",
                    description: "Upcoming programming on \(channel.name).",
                    startDate: lastEnd,
                    endDate: window.endDate,
                    category: channel.group,
                    isLive: false
                )
            )
        }
        return EPGChannelRow(channel: channel, programs: slots)
    }
}

/// Pure, testable Siri Remote channel-zapping navigator with wrap-around surfing,
/// adjacent-channel pre-warming lookup, and last-channel recall.
public struct EPGChannelNavigator: Sendable, Equatable {
    public private(set) var channels: [LineupChannel]
    public private(set) var currentChannelNumber: String?
    public private(set) var previousChannelNumber: String?

    public init(
        channels: [LineupChannel],
        currentChannelNumber: String? = nil,
        previousChannelNumber: String? = nil
    ) {
        self.channels = channels
        self.currentChannelNumber = currentChannelNumber
        self.previousChannelNumber = previousChannelNumber
    }

    /// Replaces the navigable channel list while preserving current/previous numbers if still present.
    public mutating func updateChannels(_ newChannels: [LineupChannel]) {
        self.channels = newChannels
        if let current = currentChannelNumber, channel(forNumber: current) == nil {
            currentChannelNumber = nil
        }
        if let previous = previousChannelNumber, channel(forNumber: previous) == nil {
            previousChannelNumber = nil
        }
    }

    /// Looks up a channel by its channel number (case-insensitive).
    public func channel(forNumber number: String) -> LineupChannel? {
        channels.first { $0.number.caseInsensitiveCompare(number) == .orderedSame }
    }

    /// Returns the index of `number` inside `channels`.
    public func index(of number: String) -> Int? {
        channels.firstIndex { $0.number.caseInsensitiveCompare(number) == .orderedSame }
    }

    /// Returns the next channel after `number`, wrapping around to the start.
    public func nextChannel(after number: String) -> LineupChannel? {
        guard !channels.isEmpty else { return nil }
        guard let idx = index(of: number) else { return channels.first }
        return channels[(idx + 1) % channels.count]
    }

    /// Returns the previous channel before `number`, wrapping around to the end.
    public func previousChannel(before number: String) -> LineupChannel? {
        guard !channels.isEmpty else { return nil }
        guard let idx = index(of: number) else { return channels.last }
        return channels[(idx - 1 + channels.count) % channels.count]
    }

    /// Returns the adjacent channels around `number` for player pre-warming.
    /// Avoids duplicating the current channel when the lineup has 1 channel.
    public func adjacentChannels(around number: String) -> (previous: LineupChannel?, next: LineupChannel?) {
        guard channels.count > 1 else { return (nil, nil) }
        let prev = previousChannel(before: number)
        let next = nextChannel(after: number)
        if channels.count == 2 {
            // In a 2-channel lineup, prev and next are the same other channel; pre-warm it once as next.
            return (nil, next)
        }
        return (prev, next)
    }

    /// Tunes to a specific channel number, recording the prior channel for last-channel recall.
    @discardableResult
    public mutating func tune(to number: String) -> LineupChannel? {
        guard let target = channel(forNumber: number) else { return nil }
        if let current = currentChannelNumber,
           current.caseInsensitiveCompare(target.number) != .orderedSame {
            previousChannelNumber = current
        }
        currentChannelNumber = target.number
        return target
    }

    /// Steps `delta` channels from `currentChannelNumber` (positive = Ch+, negative = Ch-)
    /// with wrap-around, recording the prior channel for recall.
    @discardableResult
    public mutating func zap(delta: Int) -> LineupChannel? {
        guard !channels.isEmpty else { return nil }
        guard let current = currentChannelNumber, let idx = index(of: current) else {
            let fallback = delta >= 0 ? channels[0] : channels[channels.count - 1]
            currentChannelNumber = fallback.number
            return fallback
        }
        let count = channels.count
        let wrapped = ((idx + delta) % count + count) % count
        let target = channels[wrapped]
        if target.number.caseInsensitiveCompare(current) != .orderedSame {
            previousChannelNumber = current
        }
        currentChannelNumber = target.number
        return target
    }

    /// Switches back to the previously watched channel, swapping current and previous.
    @discardableResult
    public mutating func recallPrevious() -> LineupChannel? {
        guard let previous = previousChannelNumber,
              let target = channel(forNumber: previous) else {
            return nil
        }
        let priorCurrent = currentChannelNumber
        currentChannelNumber = target.number
        previousChannelNumber = priorCurrent
        return target
    }
}

extension EPGProgramSlot {
    /// True for the placeholder / filler slots `EPGChannelRow.from(channel:window:)` invents when the lineup has no
    /// now/next data (or to pad the end of the window). Real lineup and Emby `/LiveTv/Programs` slots are never synthesized.
    public var isSynthesized: Bool {
        if subTitle == "Scheduled Broadcast" { return true }
        if let description, description.hasPrefix("Live broadcast on channel ") { return true }
        return false
    }
}

extension EPGChannelRow {
    /// Number of real (non-synthesized) programs on this row that have not ended by `now`.
    public func upcomingRealProgramCount(at now: Date) -> Int {
        programs.reduce(0) { $0 + ((!$1.isSynthesized && $1.endDate > now) ? 1 : 0) }
    }

    /// Overlays WBRB's live `currentProgram` and `nextProgram` onto `slots` for WBRB virtual channels
    /// (`channel.isWbrbVirtual`), replacing any stale Emby XMLTV slots that overlap WBRB's live schedule.
    public static func overlayingWBRBLivePrograms(
        channel: LineupChannel,
        onto slots: [EPGProgramSlot]
    ) -> [EPGProgramSlot] {
        guard channel.isWbrbVirtual else { return slots }
        var liveSlots: [EPGProgramSlot] = []
        if let current = channel.currentProgram {
            liveSlots.append(EPGProgramSlot(channelNumber: channel.number, program: current, category: channel.group))
        }
        if let next = channel.nextProgram {
            liveSlots.append(EPGProgramSlot(channelNumber: channel.number, program: next, category: channel.group))
        }
        guard !liveSlots.isEmpty else { return slots }
        let liveStart = liveSlots.map(\.startDate).min() ?? .distantFuture
        let liveEnd = liveSlots.map(\.endDate).max() ?? .distantPast
        let nonOverlapping = slots.filter { slot in
            !slot.isSynthesized && (slot.startDate >= liveEnd || slot.endDate <= liveStart)
        }
        return (liveSlots + nonOverlapping).sorted { $0.startDate < $1.startDate }
    }

    /// Non-destructive refresh of one row: takes the fresh lineup metadata (name, logo, stream URL, now/next) but keeps
    /// an already-loaded multi-hour schedule from `existing` while it is still current, so a lineup refresh never wipes
    /// schedules that were fetched from `/LiveTv/Programs` (or hydrated from the disk cache).
    /// For WBRB virtual channels, fresh live `currentProgram`/`nextProgram` always override overlapping stale slots.
    public static func merging(
        fresh channel: LineupChannel,
        existing: EPGChannelRow?,
        window: EPGTimelineWindow,
        now: Date = Date()
    ) -> EPGChannelRow {
        let freshRow = EPGChannelRow.from(channel: channel, window: window)
        guard let existing,
              existing.currentProgram(at: now) != nil,
              existing.programs.count > freshRow.programs.count,
              existing.upcomingRealProgramCount(at: now) > 0 else {
            return freshRow
        }
        if channel.isWbrbVirtual, (channel.currentProgram != nil || channel.nextProgram != nil) {
            let merged = overlayingWBRBLivePrograms(channel: channel, onto: existing.programs)
            return EPGChannelRow(channel: channel, programs: merged)
        }
        return EPGChannelRow(channel: channel, programs: existing.programs)
    }

    /// Merges a fresh lineup into existing rows in place (matched by channel number), preserving loaded schedules.
    public static func mergeLineup(
        _ channels: [LineupChannel],
        into existingRows: [EPGChannelRow],
        window: EPGTimelineWindow,
        now: Date = Date()
    ) -> [EPGChannelRow] {
        var byNumber: [String: EPGChannelRow] = [:]
        byNumber.reserveCapacity(existingRows.count)
        for row in existingRows where byNumber[row.channel.number] == nil {
            byNumber[row.channel.number] = row
        }
        return channels.map { channel in
            merging(fresh: channel, existing: byNumber[channel.number], window: window, now: now)
        }
    }
}

/// Thread-safe, actor-isolated EPG cache with disk persistence and fast off-main-thread filtering for 3,700+ channels.
///
/// The cache lives in `Application Support` (which the system does not purge, unlike `Caches`). If that location is not
/// writable (some tvOS configurations) it transparently falls back to `Caches`. Reads check the primary location first and
/// then the legacy `Caches` copy, so a guide cached by an older build is still picked up once.
///
/// `loadLatest` returns whatever snapshot exists **regardless of age** so the guide can render on frame 1;
/// the TTL only drives `isFresh` / `loadValid` (a hint that a background refresh is due).
public actor EPGCacheStore {
    public struct Snapshot: Codable, Sendable, Equatable {
        public let savedAt: Date
        public let window: EPGTimelineWindow
        public let rows: [EPGChannelRow]
        /// Lineup channel number -> Emby `/LiveTv` channel id, so `/LiveTv/Programs` can start before the channel index loads.
        public let channelIdMap: [String: String]

        public init(
            savedAt: Date,
            window: EPGTimelineWindow,
            rows: [EPGChannelRow],
            channelIdMap: [String: String] = [:]
        ) {
            self.savedAt = savedAt
            self.window = window
            self.rows = rows
            self.channelIdMap = channelIdMap
        }

        enum CodingKeys: String, CodingKey { case savedAt, window, rows, channelIdMap }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.savedAt = try container.decode(Date.self, forKey: .savedAt)
            self.window = try container.decode(EPGTimelineWindow.self, forKey: .window)
            self.rows = try container.decode([EPGChannelRow].self, forKey: .rows)
            // Snapshots written by older builds have no map.
            self.channelIdMap = try container.decodeIfPresent([String: String].self, forKey: .channelIdMap) ?? [:]
        }

        /// Real (non-synthesized) programs that have not ended by `now`.
        public func upcomingRealProgramCount(at now: Date) -> Int {
            rows.reduce(0) { $0 + $1.upcomingRealProgramCount(at: now) }
        }
    }

    /// What `save` did.
    public enum SaveOutcome: Sendable, Equatable {
        case saved
        /// Written to the legacy `Caches` location because the primary directory was not writable.
        case savedToFallback
        /// Not written: the new snapshot was empty or far sparser than the fuller guide already cached.
        case skippedSparse
    }

    private let primaryURL: URL
    private let legacyURL: URL?
    private let ttlSeconds: TimeInterval
    private var memorySnapshot: Snapshot?

    /// - Parameters:
    ///   - cacheDirectory: Explicit directory (tests). Default: `Application Support/EmbyKit`.
    ///   - legacyDirectory: Extra read-only / write-fallback directory. Default (when `cacheDirectory` is nil): `Caches`.
    public init(
        cacheDirectory: URL? = nil,
        legacyDirectory: URL? = nil,
        filename: String = "epg-timeline-cache.json",
        ttlSeconds: TimeInterval = 900
    ) {
        let fm = FileManager.default
        if let cacheDirectory {
            self.primaryURL = cacheDirectory.appendingPathComponent(filename)
            self.legacyURL = legacyDirectory?.appendingPathComponent(filename)
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.primaryURL = support.appendingPathComponent("EmbyKit", isDirectory: true).appendingPathComponent(filename)
            let caches = legacyDirectory ?? fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            self.legacyURL = caches?.appendingPathComponent(filename)
        }
        self.ttlSeconds = max(1, ttlSeconds)
    }

    /// Where the cache is written first (for diagnostics and tests).
    public nonisolated var primaryFileURL: URL { primaryURL }

    /// Saves a timeline snapshot to memory and disk. A snapshot with no rows, or with less than half the upcoming real
    /// programs of a fuller guide that is already cached, is skipped so a sparse lineup-only refresh can never clobber it.
    @discardableResult
    public func save(
        window: EPGTimelineWindow,
        rows: [EPGChannelRow],
        channelIdMap: [String: String] = [:],
        now: Date = Date()
    ) throws -> SaveOutcome {
        guard !rows.isEmpty else { return .skippedSparse }
        // Never lose a known channel-id map just because a later snapshot was built before the channel index finished.
        let existing = loadLatest()
        var map = channelIdMap
        if map.isEmpty, let previous = existing?.channelIdMap { map = previous }

        let snapshot = Snapshot(savedAt: now, window: window, rows: rows, channelIdMap: map)
        if let existing {
            let existingCount = existing.upcomingRealProgramCount(at: now)
            let newCount = snapshot.upcomingRealProgramCount(at: now)
            if existingCount > 0, newCount * 2 < existingCount {
                return .skippedSparse
            }
        }
        self.memorySnapshot = snapshot

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        do {
            try Self.write(data, to: primaryURL)
            return .saved
        } catch {
            guard let legacyURL else { throw error }
            try Self.write(data, to: legacyURL)
            return .savedToFallback
        }
    }

    private static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    /// Loads the cached snapshot **regardless of age** (memory, then Application Support, then the legacy Caches copy).
    /// Use `isFresh(_:now:)` to decide whether a background refresh is due.
    public func loadLatest() -> Snapshot? {
        if let cached = memorySnapshot { return cached }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var candidates: [Snapshot] = []
        for url in [primaryURL, legacyURL].compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url), let decoded = try? decoder.decode(Snapshot.self, from: data) {
                candidates.append(decoded)
                // The primary location wins when it exists; the legacy copy is only a one-time fallback.
                if url == primaryURL { break }
            }
        }
        guard let newest = candidates.max(by: { $0.savedAt < $1.savedAt }) else { return nil }
        self.memorySnapshot = newest
        return newest
    }

    /// Whether `snapshot` is younger than the TTL (a hint only; stale snapshots are still shown).
    public func isFresh(_ snapshot: Snapshot, now: Date = Date()) -> Bool {
        now.timeIntervalSince(snapshot.savedAt) <= ttlSeconds
    }

    /// Loads the snapshot only while it is within the TTL.
    public func loadValid(now: Date = Date()) -> Snapshot? {
        guard let snapshot = loadLatest(), isFresh(snapshot, now: now) else { return nil }
        return snapshot
    }

    /// Filters cached rows off the main thread by tier, sourceId, and optional search text.
    public func filteredRows(
        tier: ChannelTier? = nil,
        sourceId: String? = nil,
        searchQuery: String? = nil,
        now: Date = Date()
    ) -> [EPGChannelRow] {
        guard let snapshot = loadValid(now: now) else { return [] }
        let trimmedQuery = searchQuery?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return snapshot.rows.filter { row in
            if let tier, row.channel.tier != tier {
                return false
            }
            if let sourceId, row.channel.sourceId != sourceId {
                return false
            }
            if let query = trimmedQuery, !query.isEmpty {
                let matchesChannel = row.channel.name.lowercased().contains(query)
                    || row.channel.number.lowercased().contains(query)
                let matchesProgram = row.programs.contains { $0.title.lowercased().contains(query) }
                if !matchesChannel && !matchesProgram {
                    return false
                }
            }
            return true
        }
    }

    /// Clears the in-memory snapshot and the on-disk JSON files (primary and legacy).
    public func clear() throws {
        memorySnapshot = nil
        for url in [primaryURL, legacyURL].compactMap({ $0 }) where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
