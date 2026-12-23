import Foundation
import XCTest
@testable import EmbyKit

final class EPGTimelineTests: XCTestCase {
    private func makeChannel(
        number: String,
        name: String,
        tier: ChannelTier = .local,
        sourceId: String = "demo"
    ) -> LineupChannel {
        LineupChannel(
            number: number,
            name: name,
            group: tier.displayName,
            tier: tier,
            sourceId: sourceId,
            sourceName: tier.displayName,
            streamUrl: "https://example.com/stream/\(number).m3u8",
            health: .online,
            isLocal: tier == .local,
            isWbrbVirtual: tier == .wbrb
        )
    }

    func testTimelineWindowGeneratesHalfHourSlotsAndOffsets() {
        let start = Date(timeIntervalSince1970: 1_700_000_400) // exact 30-min boundary
        let end = start.addingTimeInterval(4 * 3600)
        let window = EPGTimelineWindow(startDate: start, endDate: end, slotIntervalMinutes: 30)

        XCTAssertEqual(window.timeSlots.count, 8)
        XCTAssertEqual(window.timeSlots.first, start)
        XCTAssertEqual(window.timeSlots.last, end.addingTimeInterval(-1800))
        XCTAssertEqual(window.totalMinutes, 240, accuracy: 0.001)

        XCTAssertEqual(window.fractionOffset(for: start), 0.0, accuracy: 0.0001)
        XCTAssertEqual(window.fractionOffset(for: start.addingTimeInterval(2 * 3600)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(window.fractionOffset(for: end), 1.0, accuracy: 0.0001)
        XCTAssertEqual(window.fractionOffset(for: start.addingTimeInterval(-600)), 0.0, accuracy: 0.0001)
        XCTAssertEqual(window.fractionOffset(for: end.addingTimeInterval(600)), 1.0, accuracy: 0.0001)
    }

    func testProgramSlotClampingAndProgress() {
        let start = Date(timeIntervalSince1970: 1_700_000_400)
        let end = start.addingTimeInterval(2 * 3600)
        let window = EPGTimelineWindow(startDate: start, endDate: end, slotIntervalMinutes: 30)

        // Straddles window start: starts 30 min before window, ends 30 min after window start
        let straddlingStart = EPGProgramSlot(
            channelNumber: "2.1",
            title: "Early News",
            startDate: start.addingTimeInterval(-1800),
            endDate: start.addingTimeInterval(1800)
        )
        let clampedStart = straddlingStart.clampedRange(within: window)
        XCTAssertEqual(clampedStart?.lowerBound, start)
        XCTAssertEqual(clampedStart?.upperBound, start.addingTimeInterval(1800))
        XCTAssertEqual(window.leadingFraction(for: straddlingStart), 0.0, accuracy: 0.0001)
        XCTAssertEqual(window.widthFraction(for: straddlingStart), 0.25, accuracy: 0.0001)
        XCTAssertEqual(straddlingStart.durationMinutes, 60, accuracy: 0.001)
        XCTAssertEqual(straddlingStart.progress(at: start), 0.5, accuracy: 0.0001)
        XCTAssertTrue(straddlingStart.isAiring(at: start))

        // Straddles window end: starts 30 min before window end, ends 30 min after
        let straddlingEnd = EPGProgramSlot(
            channelNumber: "2.1",
            title: "Late Movie",
            startDate: end.addingTimeInterval(-1800),
            endDate: end.addingTimeInterval(1800)
        )
        let clampedEnd = straddlingEnd.clampedRange(within: window)
        XCTAssertEqual(clampedEnd?.lowerBound, end.addingTimeInterval(-1800))
        XCTAssertEqual(clampedEnd?.upperBound, end)
        XCTAssertEqual(window.leadingFraction(for: straddlingEnd), 0.75, accuracy: 0.0001)
        XCTAssertEqual(window.widthFraction(for: straddlingEnd), 0.25, accuracy: 0.0001)

        // Completely outside window
        let pastSlot = EPGProgramSlot(
            channelNumber: "2.1",
            title: "Old Show",
            startDate: start.addingTimeInterval(-7200),
            endDate: start.addingTimeInterval(-3600)
        )
        XCTAssertNil(pastSlot.clampedRange(within: window))
        XCTAssertEqual(pastSlot.progress(at: start), 1.0, accuracy: 0.0001)
    }

    func testChannelRowCurrentAndNextProgramLookup() {
        let start = Date(timeIntervalSince1970: 1_700_000_400)
        let ch = makeChannel(number: "4.1", name: "WNBC Demo")
        let slot1 = EPGProgramSlot(
            channelNumber: "4.1",
            title: "Afternoon Live",
            startDate: start,
            endDate: start.addingTimeInterval(1800)
        )
        let slot2 = EPGProgramSlot(
            channelNumber: "4.1",
            title: "Evening News",
            startDate: start.addingTimeInterval(1800),
            endDate: start.addingTimeInterval(3600)
        )
        // Pass unsorted to verify row sorts chronologically
        let row = EPGChannelRow(channel: ch, programs: [slot2, slot1])

        let midFirst = start.addingTimeInterval(900)
        XCTAssertEqual(row.currentProgram(at: midFirst)?.title, "Afternoon Live")
        XCTAssertEqual(row.nextProgram(at: midFirst)?.title, "Evening News")
        XCTAssertEqual(row.currentProgram(at: start.addingTimeInterval(1800))?.title, "Evening News")
        XCTAssertNil(row.nextProgram(at: start.addingTimeInterval(1800)))
    }

    func testChannelNavigatorWrapAroundAdjacentAndRecall() {
        let channels = [
            makeChannel(number: "2.1", name: "CBS Local"),
            makeChannel(number: "4.1", name: "NBC Local"),
            makeChannel(number: "100", name: "WBRB Toons", tier: .wbrb),
            makeChannel(number: "2001", name: "FAST Cinema", tier: .fast)
        ]
        var nav = EPGChannelNavigator(channels: channels)

        // Wrap-around helpers
        XCTAssertEqual(nav.nextChannel(after: "2001")?.number, "2.1")
        XCTAssertEqual(nav.previousChannel(before: "2.1")?.number, "2001")

        // Adjacent channels for pre-warming
        let adj = nav.adjacentChannels(around: "2.1")
        XCTAssertEqual(adj.previous?.number, "2001")
        XCTAssertEqual(adj.next?.number, "4.1")

        // Tune + zap + recall
        XCTAssertEqual(nav.tune(to: "2.1")?.number, "2.1")
        XCTAssertNil(nav.previousChannelNumber)

        XCTAssertEqual(nav.zap(delta: 1)?.number, "4.1")
        XCTAssertEqual(nav.previousChannelNumber, "2.1")

        XCTAssertEqual(nav.tune(to: "2001")?.number, "2001")
        XCTAssertEqual(nav.previousChannelNumber, "4.1")

        // Recall swaps current (2001) and previous (4.1)
        XCTAssertEqual(nav.recallPrevious()?.number, "4.1")
        XCTAssertEqual(nav.currentChannelNumber, "4.1")
        XCTAssertEqual(nav.previousChannelNumber, "2001")

        // Wrap backwards from 2.1 -> 2001
        nav.tune(to: "2.1")
        XCTAssertEqual(nav.zap(delta: -1)?.number, "2001")
    }

    func testCacheStoreRoundTripTTLAndTierFiltering() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmbyKitEPGCacheTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = EPGCacheStore(cacheDirectory: tempDir, ttlSeconds: 300)
        let now = Date(timeIntervalSince1970: 1_700_000_400)
        let window = EPGTimelineWindow.standard(around: now, hours: 4)

        let rows = [
            EPGChannelRow.from(channel: makeChannel(number: "2.1", name: "Local News", tier: .local), window: window),
            EPGChannelRow.from(channel: makeChannel(number: "100", name: "WBRB Retro", tier: .wbrb), window: window),
            EPGChannelRow.from(channel: makeChannel(number: "2001", name: "FAST Movies", tier: .fast), window: window)
        ]

        try await store.save(window: window, rows: rows, now: now)

        // Fresh store instance reading from disk
        let reloadedStore = EPGCacheStore(cacheDirectory: tempDir, ttlSeconds: 300)
        let snapshot = await reloadedStore.loadValid(now: now.addingTimeInterval(120))
        XCTAssertEqual(snapshot?.rows.count, 3)

        let wbrbOnly = await reloadedStore.filteredRows(tier: .wbrb, now: now.addingTimeInterval(120))
        XCTAssertEqual(wbrbOnly.map(\.channel.number), ["100"])

        let searchMatch = await reloadedStore.filteredRows(searchQuery: "movies", now: now.addingTimeInterval(120))
        XCTAssertEqual(searchMatch.map(\.channel.number), ["2001"])

        // Expired TTL returns nil
        let expired = await reloadedStore.loadValid(now: now.addingTimeInterval(600))
        XCTAssertNil(expired)

        try await reloadedStore.clear()
        let afterClear = await reloadedStore.loadValid(now: now)
        XCTAssertNil(afterClear)
    }

    func testWBRBVirtualChannelPrefersLiveLineupOverStaleEmbyXMLTV() {
        let now = Date(timeIntervalSince1970: 1_700_000_900)
        let window = EPGTimelineWindow(
            startDate: now.addingTimeInterval(-900),
            endDate: now.addingTimeInterval(3600 * 4)
        )
        let wbrbCurrent = LineupProgram(
            title: "The Twilight Zone",
            subTitle: "A Little Sleep",
            startUtc: now.addingTimeInterval(-600),
            endUtc: now.addingTimeInterval(1200)
        )
        let wbrbNext = LineupProgram(
            title: "The Adventures of Ozzie & Harriet",
            startUtc: now.addingTimeInterval(1200),
            endUtc: now.addingTimeInterval(3000)
        )
        let wnbc = LineupChannel(
            number: "4",
            name: "WNBC 4 (NBC)",
            tier: .local,
            streamUrl: "http://192.168.1.244:9096/emby/RightBack/LiveTv/Stream/4",
            isWbrbVirtual: true,
            currentProgram: wbrbCurrent,
            nextProgram: wbrbNext
        )
        let staleEmbyPrograms = [
            LiveTVProgram(
                id: "stale-1",
                channelId: "emby-4",
                name: "Alfred Hitchcock Presents",
                startDate: now.addingTimeInterval(-900),
                endDate: now.addingTimeInterval(900)
            ),
            LiveTVProgram(
                id: "future-1",
                channelId: "emby-4",
                name: "Late Night Movie",
                startDate: now.addingTimeInterval(3600),
                endDate: now.addingTimeInterval(7200)
            )
        ]

        let liveRow = EPGChannelRow.live(channel: wnbc, embyPrograms: staleEmbyPrograms, window: window)
        XCTAssertEqual(liveRow.currentProgram(at: now)?.title, "The Twilight Zone")
        XCTAssertEqual(liveRow.nextProgram(at: now)?.title, "The Adventures of Ozzie & Harriet")
        XCTAssertTrue(liveRow.programs.contains { $0.title == "Late Night Movie" })
        XCTAssertFalse(liveRow.programs.contains { $0.title == "Alfred Hitchcock Presents" })

        // Verify merging() also updates stale cached rows with fresh WBRB live programs
        let staleExisting = EPGChannelRow(
            channel: wnbc,
            programs: [
                EPGProgramSlot(channelNumber: "4", title: "Alfred Hitchcock Presents", startDate: now.addingTimeInterval(-900), endDate: now.addingTimeInterval(900)),
                EPGProgramSlot(channelNumber: "4", title: "Stale Slot 2", startDate: now.addingTimeInterval(900), endDate: now.addingTimeInterval(2700)),
                EPGProgramSlot(channelNumber: "4", title: "Late Night Movie", startDate: now.addingTimeInterval(3600), endDate: now.addingTimeInterval(7200)),
                EPGProgramSlot(channelNumber: "4", title: "Overnight Classic", startDate: now.addingTimeInterval(7200), endDate: now.addingTimeInterval(10800))
            ]
        )
        let merged = EPGChannelRow.merging(fresh: wnbc, existing: staleExisting, window: window, now: now)
        XCTAssertEqual(merged.currentProgram(at: now)?.title, "The Twilight Zone")
        XCTAssertEqual(merged.nextProgram(at: now)?.title, "The Adventures of Ozzie & Harriet")
        XCTAssertTrue(merged.programs.contains { $0.title == "Late Night Movie" })
    }
}
