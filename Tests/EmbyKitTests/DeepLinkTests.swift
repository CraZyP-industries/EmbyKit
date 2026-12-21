import Foundation
import XCTest
@testable import EmbyKit

final class DeepLinkTests: XCTestCase {
    private func parse(_ string: String) -> RightBackDeepLink? {
        RightBackDeepLink(url: URL(string: string)!)
    }

    func testParseWBRBChannelDeepLink() {
        let parsed = parse("wbrb://channel/4.1")
        XCTAssertEqual(parsed, .tune(channelNumber: "4.1"))
        XCTAssertEqual(parsed?.wbrbURL?.absoluteString, "wbrb://channel/4.1")
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://tune/4.1")
        XCTAssertEqual(parse("wbrb://channel/2"), .tune(channelNumber: "2"))
    }

    func testParseAppTuneRoutesAndAlias() {
        XCTAssertEqual(parse("rightbacktv://tune/101"), .tune(channelNumber: "101"))
        XCTAssertEqual(parse("rightbacktv://channel/101"), .tune(channelNumber: "101"))
        // Legacy query forms still parse.
        XCTAssertEqual(parse("rightbacktv://tune?channel=4.1"), .tune(channelNumber: "4.1"))
        XCTAssertEqual(parse("rightbacktv://channel?number=7"), .tune(channelNumber: "7"))
    }

    func testParsePlayDeepLink() {
        let parsed = parse("rightbacktv://play/vod-9981")
        XCTAssertEqual(parsed, .play(itemId: "vod-9981"))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://play/vod-9981")
        XCTAssertNil(parsed?.wbrbURL)
        XCTAssertEqual(parse("rightbacktv://play?itemId=1433533"), .play(itemId: "1433533"))
    }

    func testParseGuideDeepLinkTiers() {
        XCTAssertEqual(parse("rightbacktv://guide"), .guide(tier: nil))
        XCTAssertEqual(parse("rightbacktv://guide?tier=all"), .guide(tier: nil))
        XCTAssertEqual(parse("rightbacktv://guide?tier=locals"), .guide(tier: .local))
        XCTAssertEqual(parse("rightbacktv://guide?tier=local"), .guide(tier: .local))
        XCTAssertEqual(parse("rightbacktv://guide?tier=wbrb"), .guide(tier: .wbrb))
        XCTAssertEqual(parse("rightbacktv://guide?tier=FAST"), .guide(tier: .fast))
        XCTAssertEqual(RightBackDeepLink.guide(tier: .custom).appURL?.absoluteString, "rightbacktv://guide?tier=custom")
        XCTAssertEqual(RightBackDeepLink.guide(tier: nil).appURL?.absoluteString, "rightbacktv://guide")
    }

    func testParseHealthAndVOD() {
        XCTAssertEqual(parse("rightbacktv://health"), .health)
        XCTAssertEqual(parse("rightbacktv://vod"), .vod)
        XCTAssertEqual(RightBackDeepLink.health.appURL?.absoluteString, "rightbacktv://health")
        XCTAssertEqual(RightBackDeepLink.vod.appURL?.absoluteString, "rightbacktv://vod")
        XCTAssertNil(RightBackDeepLink.health.wbrbURL)
    }

    func testCaseInsensitiveSchemesAndHosts() {
        XCTAssertEqual(parse("WBRB://Channel/2"), .tune(channelNumber: "2"))
        XCTAssertEqual(parse("RightBackTV://TUNE/101"), .tune(channelNumber: "101"))
        XCTAssertEqual(parse("rightbacktv://GUIDE?TIER=WBRB"), .guide(tier: .wbrb))
        XCTAssertEqual(parse("rightbacktv://Health"), .health)
    }

    func testURLEncodingRoundTrip() {
        let tricky = RightBackDeepLink.tune(channelNumber: "5 HD/2")
        let appURL = tricky.appURL
        XCTAssertEqual(appURL?.absoluteString, "rightbacktv://tune/5%20HD%2F2")
        XCTAssertEqual(appURL.flatMap { RightBackDeepLink(url: $0) }, tricky)
        XCTAssertEqual(tricky.wbrbURL.flatMap { RightBackDeepLink(url: $0) }, tricky)

        XCTAssertEqual(parse("wbrb://channel/Fox%20Sports%201"), .tune(channelNumber: "Fox Sports 1"))
        let item = RightBackDeepLink.play(itemId: "a b&c")
        XCTAssertEqual(item.appURL.flatMap { RightBackDeepLink(url: $0) }, item)
    }

    func testColdLaunchAndAutomationURLs() {
        // Exactly what Home Assistant `media_player.play_media` / Siri Shortcuts "Open URL" send.
        XCTAssertEqual(RightBackDeepLink(string: " wbrb://channel/2 \n"), .tune(channelNumber: "2"))
        XCTAssertEqual(RightBackDeepLink(string: "rightbacktv://guide?tier=wbrb"), .guide(tier: .wbrb))
        XCTAssertEqual(RightBackDeepLink(string: "rightbacktv://play/1433533"), .play(itemId: "1433533"))
        XCTAssertNil(RightBackDeepLink(string: "not a url"))
    }

    func testParseMultiviewDeepLinkCapsAtFourChannels() {
        let parsed = parse("rightbacktv://multiview?channels=4.1,7.1,2.1,5.1,9.1")
        XCTAssertEqual(parsed, .multiview(channels: ["4.1", "7.1", "2.1", "5.1"]))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://multiview?channels=4.1,7.1,2.1,5.1")
    }

    func testParseMultiviewDeepLinkWithoutChannelsOpensDefaults() {
        XCTAssertEqual(parse("rightbacktv://multiview"), .multiview(channels: []))
        XCTAssertEqual(parse("rightbacktv://multiview?channels=2,33,48,53"), .multiview(channels: ["2", "33", "48", "53"]))
        XCTAssertEqual(RightBackDeepLink.multiview(channels: []).appURL?.absoluteString, "rightbacktv://multiview")
    }

    func testParseSourceDeepLink() {
        let parsed = parse("rightbacktv://source?id=pluto-us")
        XCTAssertEqual(parsed, .source(id: "pluto-us"))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://source/pluto-us")
        XCTAssertEqual(parse("rightbacktv://source/pluto-us"), .source(id: "pluto-us"))
    }

    func testInvalidURLsReturnNil() {
        XCTAssertNil(parse("https://crazypproductions.com/rightback-tv"))
        XCTAssertNil(parse("rightbacktv://unknown"))
        XCTAssertNil(parse("rightbacktv://tune"))
        XCTAssertNil(parse("rightbacktv://play"))
        XCTAssertNil(parse("wbrb://channel/"))
        XCTAssertNil(parse("wbrb://guide"))
    }
}
