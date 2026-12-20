import Foundation
import XCTest
@testable import EmbyKit

final class DeepLinkTests: XCTestCase {
    func testParseWBRBChannelDeepLink() {
        let url = URL(string: "wbrb://channel/4.1")!
        let parsed = RightBackDeepLink(url: url)
        XCTAssertEqual(parsed, .tune(channelNumber: "4.1"))
        XCTAssertEqual(parsed?.wbrbURL?.absoluteString, "wbrb://channel/4.1")
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://tune?channel=4.1")
    }

    func testParseAppTuneDeepLink() {
        let url = URL(string: "rightbacktv://tune?channel=4.1")!
        XCTAssertEqual(RightBackDeepLink(url: url), .tune(channelNumber: "4.1"))
    }

    func testParsePlayDeepLink() {
        let url = URL(string: "rightbacktv://play?itemId=vod-9981")!
        let parsed = RightBackDeepLink(url: url)
        XCTAssertEqual(parsed, .play(itemId: "vod-9981"))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://play?itemId=vod-9981")
        XCTAssertNil(parsed?.wbrbURL)
    }

    func testParseGuideDeepLink() {
        let allGuide = RightBackDeepLink(url: URL(string: "rightbacktv://guide")!)
        XCTAssertEqual(allGuide, .guide(tier: nil))

        let localGuide = RightBackDeepLink(url: URL(string: "rightbacktv://guide?tier=local")!)
        XCTAssertEqual(localGuide, .guide(tier: .local))
        XCTAssertEqual(localGuide?.appURL?.absoluteString, "rightbacktv://guide?tier=local")
    }

    func testParseMultiviewDeepLinkCapsAtFourChannels() {
        let url = URL(string: "rightbacktv://multiview?channels=4.1,7.1,2.1,5.1,9.1")!
        let parsed = RightBackDeepLink(url: url)
        XCTAssertEqual(parsed, .multiview(channels: ["4.1", "7.1", "2.1", "5.1"]))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://multiview?channels=4.1,7.1,2.1,5.1")
    }

    func testParseSourceDeepLink() {
        let url = URL(string: "rightbacktv://source?id=pluto-us")!
        let parsed = RightBackDeepLink(url: url)
        XCTAssertEqual(parsed, .source(id: "pluto-us"))
        XCTAssertEqual(parsed?.appURL?.absoluteString, "rightbacktv://source?id=pluto-us")
    }

    func testInvalidURLsReturnNil() {
        XCTAssertNil(RightBackDeepLink(url: URL(string: "https://crazypproductions.com/rightback-tv")!))
        XCTAssertNil(RightBackDeepLink(url: URL(string: "rightbacktv://unknown")!))
        XCTAssertNil(RightBackDeepLink(url: URL(string: "rightbacktv://tune")!))
        XCTAssertNil(RightBackDeepLink(url: URL(string: "wbrb://channel/")!))
    }
}
