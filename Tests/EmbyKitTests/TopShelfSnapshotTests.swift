import Foundation
import XCTest
@testable import EmbyKit

final class TopShelfSnapshotTests: XCTestCase {
    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("topshelf-tests-\(UUID().uuidString)", isDirectory: true)
    }

    private var sample: TopShelfSnapshot {
        TopShelfSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            liveChannels: [
                TopShelfChannelItem(channelNumber: "2", channelName: "WCBS 2 (CBS)", tier: .local, programTitle: "Roseanne", subtitle: "Happy Trailers", artworkURL: "https://img.example.com/wcbs.png", progressPercent: 46.1),
                TopShelfChannelItem(channelNumber: "101", channelName: "WBRB Classic TV", tier: .wbrb)
            ],
            continueWatching: [
                TopShelfMediaItem(itemId: "1433", title: "Ricky, the Bullfighter", subtitle: "Ozzie & Harriet · S1E3", progressPercent: 33.3)
            ]
        )
    }

    func testRoundTripAndDeepLinks() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfSnapshotStore(directory: dir)
        XCTAssertNil(store.load())

        try store.save(sample)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded, sample)
        XCTAssertEqual(loaded.liveChannels[0].deepLink, "wbrb://channel/2")
        XCTAssertEqual(loaded.liveChannels[0].displayTitle, "2 · WCBS 2 (CBS)")
        XCTAssertEqual(loaded.continueWatching[0].deepLink, "rightbacktv://play/1433")

        store.clear()
        XCTAssertNil(store.load())
    }

    func testFreshnessWindow() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfSnapshotStore(directory: dir)
        let snapshot = sample
        try store.save(snapshot)

        let t0 = snapshot.generatedAt
        XCTAssertNotNil(store.loadFresh(now: t0.addingTimeInterval(60)))
        XCTAssertNotNil(store.loadFresh(now: t0.addingTimeInterval(5 * 3600)))
        XCTAssertNil(store.loadFresh(now: t0.addingTimeInterval(7 * 3600)))
        XCTAssertNotNil(store.loadFresh(now: t0.addingTimeInterval(7 * 3600), maxAge: 8 * 3600))
        XCTAssertTrue(snapshot.isFresh(now: t0))
        XCTAssertFalse(snapshot.isFresh(now: t0.addingTimeInterval(-3600)))
    }

    func testCorruptFileYieldsNil() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = TopShelfSnapshotStore(directory: dir)
        try Data("{not json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.load())
        XCTAssertNil(store.loadFresh())
    }

    func testEmptySnapshotIsNeverFresh() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfSnapshotStore(directory: dir)
        try store.save(TopShelfSnapshot(liveChannels: [], continueWatching: []))
        XCTAssertNil(store.loadFresh())
    }

    func testArtworkURLsNeverCarryCredentials() {
        XCTAssertNil(TopShelfSnapshot.sanitizedArtworkURL("http://host/a.png?api_key=abc"))
        XCTAssertNil(TopShelfSnapshot.sanitizedArtworkURL("http://host/a.png?X-Emby-Token=abc"))
        XCTAssertNil(TopShelfSnapshot.sanitizedArtworkURL("http://user:pw@host/a.png"))
        XCTAssertNil(TopShelfSnapshot.sanitizedArtworkURL("file:///etc/passwd"))
        XCTAssertNil(TopShelfSnapshot.sanitizedArtworkURL(""))
        XCTAssertEqual(TopShelfSnapshot.sanitizedArtworkURL("https://host/a.png?maxWidth=600"), "https://host/a.png?maxWidth=600")
        let item = TopShelfMediaItem(itemId: "1", title: "T", artworkURL: "http://host/a.png?api_key=zzz")
        XCTAssertNil(item.artworkURL)
    }

    func testLiveShapeDecodingAndSnapshotMapping() throws {
        // Shape captured from WBRB v1.1.0.0 /emby/RightBack/Client/TopShelf (fractional-second dates, no artwork, extra fields).
        let json = """
        {"GeneratedUtc":"2026-12-20T22:08:10.3560260Z","Items":[
          {"ChannelNumber":"2","ChannelName":"WCBS 2 (CBS)","SourceId":"wbrb","IsLocal":true,"IsWbrbVirtual":true,
           "StreamUrl":"http://emby.local:8096/emby/RightBack/LiveTv/stream/wcbs-2","ProgramTitle":"Roseanne","ProgramSubTitle":"Happy Trailers",
           "ProgramDescription":"Becky and Mark finally leave the Conner nest.","StartUtc":"2026-12-20T21:57:37.4978381Z",
           "EndUtc":"2026-12-20T22:20:37.7762131Z","ProgressPercent":46.1,"DeepLink":"wbrb://channel/2"},
          {"ChannelNumber":"101","ChannelName":"WBRB Classic TV","SourceId":"wbrb","IsLocal":false,"IsWbrbVirtual":true,
           "StreamUrl":"http://emby.local:8096/stream/classic","DeepLink":"wbrb://channel/101"}
        ]}
        """.data(using: .utf8)!
        let decoder = EmbyJSON.makeDecoder()
        let response = try decoder.decode(TopShelfResponse.self, from: json)
        XCTAssertEqual(response.items.count, 2)
        XCTAssertEqual(response.items[0].programSubTitle, "Happy Trailers")
        XCTAssertEqual(response.items[0].progressPercent, 46.1)
        XCTAssertNil(response.items[0].artworkUrl)

        let items = TopShelfSnapshot.channelItems(from: response)
        XCTAssertEqual(items.map(\.channelNumber), ["2", "101"])
        XCTAssertEqual(items[0].tier, .local)
        XCTAssertEqual(items[1].tier, .wbrb)
        XCTAssertEqual(items[0].subtitle, "Happy Trailers")
        XCTAssertEqual(items[0].deepLink, "wbrb://channel/2")
        // The snapshot must never carry the server stream URL (it can embed tokens).
        let encoded = try JSONEncoder().encode(TopShelfSnapshot(liveChannels: items, continueWatching: []))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("stream"))
    }

    func testLineupBuilderOrdersLocalsThenWBRBThenFast() {
        func channel(_ n: String, _ tier: ChannelTier) -> LineupChannel {
            LineupChannel(number: n, name: "Ch \(n)", tier: tier, streamUrl: "http://x/\(n)")
        }
        let lineup = [channel("1265", .fast), channel("101", .wbrb), channel("2", .local), channel("4", .local)]
        let items = TopShelfSnapshot.channelItems(from: lineup, limit: 3)
        XCTAssertEqual(items.map(\.channelNumber), ["2", "4", "101"])
    }

    func testContinueWatchingMapping() {
        let item = BaseItemDto(
            id: "42", name: "Ricky, the Bullfighter", type: "Episode",
            seriesName: "Ozzie & Harriet", parentIndexNumber: 2, indexNumber: 5,
            runTimeTicks: 10_000, userData: UserItemDataDto(playbackPositionTicks: 2_500)
        )
        let media = TopShelfMediaItem(item: item, artworkURL: URL(string: "https://host/img.jpg"))
        XCTAssertEqual(media.subtitle, "Ozzie & Harriet · S2E5")
        XCTAssertEqual(media.progressPercent, 25, accuracy: 0.01)
        XCTAssertEqual(media.deepLink, "rightbacktv://play/42")
    }

    func testAppGroupInitializerReturnsNilWhenUnavailable() throws {
        #if os(Linux)
        // Linux Foundation has no App Group container API, so this initializer must fail closed.
        XCTAssertNil(TopShelfSnapshotStore(appGroupIdentifier: "group.invalid.embykit.tests"))
        #else
        throw XCTSkip("Apple FileManager can still vend a Group Containers path without an entitlement.")
        #endif
    }

    func testDemoSnapshotIsNeverEmpty() {
        let demo = TopShelfSnapshot.demo()
        XCTAssertTrue(demo.isDemo)
        XCTAssertFalse(demo.liveChannels.isEmpty)
        XCTAssertFalse(demo.continueWatching.isEmpty)
        for channel in demo.liveChannels {
            XCTAssertNotNil(RightBackDeepLink(string: channel.deepLink))
        }
        for item in demo.continueWatching {
            XCTAssertNotNil(RightBackDeepLink(string: item.deepLink))
        }
    }
}
