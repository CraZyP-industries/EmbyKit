import Foundation
import XCTest
@testable import EmbyKit

/// Opt-in integration checks against a real Emby 4.10 + WBRB 1.1 server.
/// Skipped unless `EMBYKIT_LIVE_URL` and `EMBYKIT_LIVE_TOKEN` are present in the process environment.
/// The token is read from the environment only and is never printed or persisted.
final class LiveServerIntegrationTests: XCTestCase {
    private func liveClients() throws -> (EmbyClient, RightBackClient, AuthSession) {
        let env = ProcessInfo.processInfo.environment
        guard let urlString = env["EMBYKIT_LIVE_URL"], let url = URL(string: urlString),
              let token = env["EMBYKIT_LIVE_TOKEN"], !token.isEmpty else {
            throw XCTSkip("Set EMBYKIT_LIVE_URL and EMBYKIT_LIVE_TOKEN to run live server checks.")
        }
        let connection = ServerConnection(baseURL: url, deviceId: "embykit-live-tests")
        let userId = env["EMBYKIT_LIVE_USER_ID"] ?? ""
        let session = AuthSession(accessToken: token, userId: userId, username: "live-test")
        return (EmbyClient(connection: connection, session: session), RightBackClient(connection: connection, session: session), session)
    }

    func testLiveWbrbDecodingProgramsAndHLS() async throws {
        let (emby, wbrb, _) = try liveClients()

        let caps = try await wbrb.detectCapabilities()
        let capabilities = try XCTUnwrap(caps)
        print("LIVE caps: \(capabilities.pluginName) v\(capabilities.pluginVersion) api=\(capabilities.apiVersion) features=\(capabilities.features.count) endpoints=\(capabilities.endpoints.count)")

        let catalog = try await wbrb.fetchCatalog()
        print("LIVE catalog: sources=\(catalog.totalSources) enabled=\(catalog.enabledCount) decoded=\(catalog.catalog.count)")
        XCTAssertEqual(catalog.catalog.count, catalog.totalSources)

        let health = try await wbrb.fetchHealth()
        print("LIVE health: sources=\(health.sources.count) streams=\(health.streams.count) total=\(health.sources.map(\.total).reduce(0, +))")

        let lineup = try await wbrb.fetchLineup(dedupe: true, hideOffline: false)
        let tiers = Dictionary(grouping: lineup.channels, by: \.tier).mapValues(\.count)
        print("LIVE lineup: total=\(lineup.totalChannels) decoded=\(lineup.channels.count) tiers=\(tiers.map { "\($0.key.rawValue)=\($0.value)" }.sorted())")
        XCTAssertEqual(lineup.channels.count, lineup.totalChannels)
        XCTAssertFalse(lineup.channels.isEmpty)

        let embyChannels = try await emby.fetchLiveTVChannelIndex()
        let map = EmbyChannelMapper.map(lineup: lineup.channels, embyChannels: embyChannels)
        print("LIVE emby channels=\(embyChannels.count) mapped=\(map.count)/\(lineup.channels.count)")

        let window = EPGTimelineWindow.standard(around: Date(), hours: 4)
        let priority = EPGPriorityPlanner.initialChannels(from: lineup.channels, fastLimit: 120)
        let ids = priority.compactMap { map[$0.number] }
        let programs = try await emby.fetchPrograms(
            channelIds: ids, startDate: window.startDate, endDate: window.endDate, userId: nil
        )
        let programCount = programs.values.map(\.count).reduce(0, +)
        let rows = priority.map { channel in
            EPGChannelRow.live(channel: channel, embyPrograms: map[channel.number].flatMap { programs[$0] } ?? [], window: window)
        }
        let realRows = priority.filter { map[$0.number].flatMap { programs[$0] } != nil }.count
        print("LIVE programs: channelsRequested=\(ids.count) channelsWithPrograms=\(programs.count) programs=\(programCount) rowsFromEmby=\(realRows)/\(rows.count)")
        XCTAssertGreaterThan(programCount, 0)

        // WBRB locals (NYC) must have real multi-hour schedules.
        for number in ["2", "4", "7"] {
            guard let channel = lineup.channels.first(where: { $0.number == number }) else { continue }
            let list = map[number].flatMap { programs[$0] } ?? []
            print("LIVE local \(channel.name): \(list.count) programs, first=\(list.first?.name ?? "-")")
            XCTAssertGreaterThanOrEqual(list.count, 2)
        }

        // Real stream resolution: one FAST channel (direct HLS) and one WBRB virtual channel.
        if let fast = lineup.channels.first(where: { $0.tier == .fast && $0.streamUrl.hasPrefix("https://") }),
           let url = URL(string: fast.streamUrl) {
            let resolved = await emby.resolveLiveStream(lineupStreamURL: url, embyChannelId: map[fast.number])
            print("LIVE stream FAST ch \(fast.number): kind=\(resolved.kind.rawValue) host=\(resolved.url.host ?? "-")")
            XCTAssertEqual(resolved.kind, .direct)
        }
        if let virtual = lineup.channels.first(where: { $0.tier == .local }),
           let url = URL(string: virtual.streamUrl) {
            let resolved = await emby.resolveLiveStream(lineupStreamURL: url, embyChannelId: map[virtual.number])
            print("LIVE stream WBRB ch \(virtual.number): kind=\(resolved.kind.rawValue) note=\(resolved.note ?? "-")")
        }
    }
}
