import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import EmbyKit

private actor RecordingTransport: HTTPTransport {
    private(set) var requests: [URLRequest] = []
    private let body: Data
    init(body: String) { self.body = Data(body.utf8) }
    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        return HTTPResponseData(data: body, statusCode: 200)
    }
    func last() -> URLRequest? { requests.last }
}

final class GuideCacheSpeedupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_400)

    private func makeChannel(number: String, name: String = "Chan", tier: ChannelTier = .local) -> LineupChannel {
        LineupChannel(
            number: number, name: name, group: tier.displayName, tier: tier, sourceId: "demo",
            sourceName: tier.displayName, streamUrl: "https://example.com/\(number).m3u8",
            health: .online, isLocal: tier == .local, isWbrbVirtual: tier == .wbrb
        )
    }

    /// A row with `count` real half-hour programs starting at `start`.
    private func realRow(number: String, count: Int, start: Date) -> EPGChannelRow {
        let programs = (0..<count).map { i in
            EPGProgramSlot(
                channelNumber: number, title: "Show \(i)",
                startDate: start.addingTimeInterval(Double(i) * 1800),
                endDate: start.addingTimeInterval(Double(i + 1) * 1800)
            )
        }
        return EPGChannelRow(channel: makeChannel(number: number), programs: programs)
    }

    private func tempDir(_ tag: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("GuideCache-\(tag)-\(UUID().uuidString)")
    }

    // MARK: Step 1 - stale cache still displays, TTL is only a hint

    func testStaleCacheStillLoadsForImmediateDisplay() async throws {
        let dir = tempDir("stale"); defer { try? FileManager.default.removeItem(at: dir) }
        let store = EPGCacheStore(cacheDirectory: dir, ttlSeconds: 900)
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        try await store.save(window: window, rows: [realRow(number: "2", count: 6, start: window.startDate)], now: now)

        let reloaded = EPGCacheStore(cacheDirectory: dir, ttlSeconds: 900)
        let dayLater = now.addingTimeInterval(86_400)
        let latest = await reloaded.loadLatest()
        XCTAssertEqual(latest?.rows.count, 1)
        XCTAssertEqual(latest?.rows.first?.programs.count, 6)
        let fresh = await reloaded.isFresh(try XCTUnwrap(latest), now: dayLater)
        XCTAssertFalse(fresh, "a day-old cache is stale, which only means a background refresh is due")
        let valid = await reloaded.loadValid(now: dayLater)
        XCTAssertNil(valid, "loadValid still honours the TTL")
        let justSaved = await reloaded.isFresh(try XCTUnwrap(latest), now: now.addingTimeInterval(60))
        XCTAssertTrue(justSaved)
    }

    func testChannelIdMapRoundTripsAndOldSnapshotsWithoutMapStillDecode() async throws {
        let dir = tempDir("map"); defer { try? FileManager.default.removeItem(at: dir) }
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        let map = ["2": "emby-100", "110": "emby-201", "5000": "emby-203"]
        let store = EPGCacheStore(cacheDirectory: dir)
        try await store.save(window: window, rows: [realRow(number: "2", count: 4, start: window.startDate)], channelIdMap: map, now: now)

        let reloaded = EPGCacheStore(cacheDirectory: dir)
        let snapshot = await reloaded.loadLatest()
        XCTAssertEqual(snapshot?.channelIdMap, map)

        // A later snapshot built before the channel index finished must not erase the known map.
        try await reloaded.save(window: window, rows: [realRow(number: "2", count: 4, start: window.startDate)], channelIdMap: [:], now: now.addingTimeInterval(5))
        let again = EPGCacheStore(cacheDirectory: dir)
        let afterEmpty = await again.loadLatest()
        XCTAssertEqual(afterEmpty?.channelIdMap, map)

        // Legacy JSON (pre channelIdMap) decodes with an empty map.
        let legacyDir = tempDir("legacy-json"); defer { try? FileManager.default.removeItem(at: legacyDir) }
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let full = try encoder.encode(EPGCacheStore.Snapshot(savedAt: now, window: window, rows: [realRow(number: "2", count: 2, start: window.startDate)], channelIdMap: map))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: full) as? [String: Any])
        object.removeValue(forKey: "channelIdMap")
        try JSONSerialization.data(withJSONObject: object).write(to: legacyDir.appendingPathComponent("epg-timeline-cache.json"))
        let oldStore = EPGCacheStore(cacheDirectory: legacyDir)
        let old = await oldStore.loadLatest()
        XCTAssertEqual(old?.rows.count, 1)
        XCTAssertEqual(old?.channelIdMap, [:])
    }

    func testSparseSnapshotNeverOverwritesFullerGuide() async throws {
        let dir = tempDir("sparse"); defer { try? FileManager.default.removeItem(at: dir) }
        let store = EPGCacheStore(cacheDirectory: dir)
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        let fullRows = (0..<10).map { realRow(number: String($0), count: 8, start: window.startDate) }
        let first = try await store.save(window: window, rows: fullRows, channelIdMap: ["0": "e0"], now: now)
        XCTAssertEqual(first, .saved)

        // Lineup-only refresh: one now/next pair per channel is far sparser than 8 real programs per channel.
        let sparseRows = (0..<10).map { realRow(number: String($0), count: 1, start: window.startDate) }
        let sparse = try await store.save(window: window, rows: sparseRows, now: now.addingTimeInterval(30))
        XCTAssertEqual(sparse, .skippedSparse)
        let empty = try await store.save(window: window, rows: [], now: now.addingTimeInterval(31))
        XCTAssertEqual(empty, .skippedSparse)

        let reloaded = EPGCacheStore(cacheDirectory: dir)
        let kept = await reloaded.loadLatest()
        XCTAssertEqual(kept?.rows.map { $0.programs.count }, Array(repeating: 8, count: 10))

        // A comparable (or fuller) snapshot is accepted.
        let richer = try await store.save(window: window, rows: (0..<10).map { realRow(number: String($0), count: 7, start: window.startDate) }, now: now.addingTimeInterval(60))
        XCTAssertEqual(richer, .saved)

        // A stale guide whose programs all ended long ago never blocks a fresh snapshot.
        let staleDir = tempDir("sparse-stale"); defer { try? FileManager.default.removeItem(at: staleDir) }
        let staleStore = EPGCacheStore(cacheDirectory: staleDir)
        let oldWindow = EPGTimelineWindow.standard(around: now.addingTimeInterval(-3 * 86_400), hours: 4)
        try await staleStore.save(window: oldWindow, rows: fullRows.map { realRow(number: $0.channel.number, count: 8, start: oldWindow.startDate) }, now: now.addingTimeInterval(-3 * 86_400))
        let fresh = try await staleStore.save(window: window, rows: sparseRows, now: now)
        XCTAssertEqual(fresh, .saved)
    }

    func testLegacyCachesFileIsReadOnceWhenApplicationSupportFileIsMissing() async throws {
        let support = tempDir("support"); let legacy = tempDir("caches")
        defer { try? FileManager.default.removeItem(at: support); try? FileManager.default.removeItem(at: legacy) }
        let window = EPGTimelineWindow.standard(around: now, hours: 4)

        // An older build wrote only to the Caches location.
        let oldBuild = EPGCacheStore(cacheDirectory: legacy)
        try await oldBuild.save(window: window, rows: [realRow(number: "7", count: 3, start: window.startDate)], now: now)

        let store = EPGCacheStore(cacheDirectory: support, legacyDirectory: legacy)
        let migrated = await store.loadLatest()
        XCTAssertEqual(migrated?.rows.first?.channel.number, "7")

        // The next save goes to the primary (Application Support) location, which then wins on later loads.
        let outcome = try await store.save(window: window, rows: [realRow(number: "8", count: 3, start: window.startDate)], now: now.addingTimeInterval(10))
        XCTAssertEqual(outcome, .saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.appendingPathComponent("epg-timeline-cache.json").path))
        let next = EPGCacheStore(cacheDirectory: support, legacyDirectory: legacy)
        let loaded = await next.loadLatest()
        XCTAssertEqual(loaded?.rows.first?.channel.number, "8")
    }

    func testUnwritablePrimaryFallsBackToLegacyLocation() async throws {
        let base = tempDir("blocked"); defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // A regular file where the primary directory should be makes createDirectory fail.
        let blocker = base.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)
        let legacy = base.appendingPathComponent("caches")
        let store = EPGCacheStore(cacheDirectory: blocker.appendingPathComponent("sub"), legacyDirectory: legacy)
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        let outcome = try await store.save(window: window, rows: [realRow(number: "1", count: 3, start: window.startDate)], now: now)
        XCTAssertEqual(outcome, .savedToFallback)
        let reloaded = EPGCacheStore(cacheDirectory: blocker.appendingPathComponent("sub"), legacyDirectory: legacy)
        let loaded = await reloaded.loadLatest()
        XCTAssertEqual(loaded?.rows.count, 1)
    }

    // MARK: Step 2 - non-destructive lineup merge

    func testLineupMergeKeepsLoadedSchedulesAndRefreshesMetadata() {
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        let loaded = realRow(number: "2", count: 8, start: window.startDate)
        XCTAssertNotNil(loaded.currentProgram(at: now))

        let renamed = LineupChannel(
            number: "2", name: "Renamed 2", group: "Local", tier: .local, sourceId: "demo", sourceName: "Local",
            streamUrl: "https://example.com/new.m3u8", health: .online, isLocal: true, isWbrbVirtual: false
        )
        let newcomer = makeChannel(number: "3", name: "Newcomer")
        let merged = EPGChannelRow.mergeLineup([renamed, newcomer], into: [loaded], window: window, now: now)

        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].channel.name, "Renamed 2")
        XCTAssertEqual(merged[0].channel.streamUrl, "https://example.com/new.m3u8")
        XCTAssertEqual(merged[0].programs.count, 8, "loaded schedule survives the lineup refresh")
        XCTAssertEqual(merged[1].channel.number, "3")
        XCTAssertFalse(merged[1].programs.isEmpty)
    }

    func testLineupMergeReplacesExpiredSchedulesWithFreshNowNext() {
        let window = EPGTimelineWindow.standard(around: now, hours: 4)
        let yesterday = realRow(number: "2", count: 8, start: window.startDate.addingTimeInterval(-86_400))
        let merged = EPGChannelRow.mergeLineup([makeChannel(number: "2")], into: [yesterday], window: window, now: now)
        XCTAssertTrue(merged[0].programs.allSatisfy { $0.endDate > window.startDate }, "expired programs are dropped")
    }

    // MARK: Step 4 - lighter channel index, gzip left to URLSession

    func testChannelIndexRequestDropsImagesAndUserData() async throws {
        let transport = RecordingTransport(body: "{\"Items\":[{\"Name\":\"A\",\"Id\":\"1\",\"Number\":\"2\"}],\"TotalRecordCount\":1}")
        let connection = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!, clientName: "t", deviceName: "t", deviceId: "t", appVersion: "1")
        let client = EmbyClient(connection: connection, session: AuthSession(accessToken: "tok", userId: "u1", username: "x"), transport: transport)
        let channels = try await client.fetchLiveTVChannelIndex()
        XCTAssertEqual(channels.count, 1)
        let request = await transport.last()
        let items = URLComponents(url: try XCTUnwrap(request?.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "EnableImages" }?.value, "false")
        XCTAssertEqual(items.first { $0.name == "EnableUserData" }?.value, "false")
        XCTAssertEqual(items.first { $0.name == "AddCurrentProgram" }?.value, "false")
    }

    func testLineupRequestDoesNotOverrideAcceptEncoding() async throws {
        let body = "{\"GeneratedUtc\":\"2026-12-20T18:55:00Z\",\"TotalChannels\":0,\"VirtualChannels\":0,\"ProxyChannels\":0,\"DuplicatesRemoved\":0,\"OfflineExcluded\":0,\"TruncatedByMaxChannels\":false,\"Channels\":[]}"
        let transport = RecordingTransport(body: body)
        let connection = ServerConnection(baseURL: URL(string: "http://emby.local:8096")!, clientName: "t", deviceName: "t", deviceId: "t", appVersion: "1")
        let client = RightBackClient(connection: connection, session: AuthSession(accessToken: "tok", userId: "u1", username: "x"), transport: transport)
        _ = try await client.fetchLineup(dedupe: true, hideOffline: false)
        let request = await transport.last()
        // URLSession adds `Accept-Encoding: gzip` and transparently inflates the body unless a request header overrides it.
        XCTAssertNil(request?.value(forHTTPHeaderField: "Accept-Encoding"))
        XCTAssertEqual(request?.timeoutInterval, 120)
    }
}
