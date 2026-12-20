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

/// Thread-safe, actor-isolated EPG cache with disk persistence in `Caches` and fast
/// off-main-thread filtering for 3,700+ channels.
public actor EPGCacheStore {
    public struct Snapshot: Codable, Sendable, Equatable {
        public let savedAt: Date
        public let window: EPGTimelineWindow
        public let rows: [EPGChannelRow]

        public init(savedAt: Date, window: EPGTimelineWindow, rows: [EPGChannelRow]) {
            self.savedAt = savedAt
            self.window = window
            self.rows = rows
        }
    }

    private let fileURL: URL
    private let ttlSeconds: TimeInterval
    private var memorySnapshot: Snapshot?

    public init(
        cacheDirectory: URL? = nil,
        filename: String = "epg-timeline-cache.json",
        ttlSeconds: TimeInterval = 900
    ) {
        let baseDir = cacheDirectory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.fileURL = baseDir.appendingPathComponent(filename)
        self.ttlSeconds = max(1, ttlSeconds)
    }

    /// Saves a timeline snapshot to both memory and disk.
    public func save(window: EPGTimelineWindow, rows: [EPGChannelRow], now: Date = Date()) throws {
        let snapshot = Snapshot(savedAt: now, window: window, rows: rows)
        self.memorySnapshot = snapshot

        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Loads a non-expired snapshot from memory or disk.
    public func loadValid(now: Date = Date()) -> Snapshot? {
        if let cached = memorySnapshot, now.timeIntervalSince(cached.savedAt) <= ttlSeconds {
            return cached
        }

        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(Snapshot.self, from: data) else {
            return nil
        }

        guard now.timeIntervalSince(decoded.savedAt) <= ttlSeconds else {
            return nil
        }

        self.memorySnapshot = decoded
        return decoded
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

    /// Clears both the in-memory snapshot and the on-disk JSON file.
    public func clear() throws {
        memorySnapshot = nil
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
