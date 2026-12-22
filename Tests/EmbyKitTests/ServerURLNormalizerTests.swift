import XCTest
@testable import EmbyKit

final class ServerURLNormalizerTests: XCTestCase {
    private func strings(_ input: String) -> [String] {
        ServerURLNormalizer.candidates(from: input).map(\.absoluteString)
    }

    func testBarePrivateIPWithPortTriesHTTPFirst() {
        XCTAssertEqual(strings("192.168.1.244:9096"), ["http://192.168.1.244:9096", "https://192.168.1.244:9096"])
        XCTAssertEqual(strings("10.0.0.5:8096"), ["http://10.0.0.5:8096", "https://10.0.0.5:8096"])
        XCTAssertEqual(strings("172.20.1.9"), ["http://172.20.1.9", "https://172.20.1.9"])
        XCTAssertEqual(strings("127.0.0.1:8096").first, "http://127.0.0.1:8096")
    }

    func testLocalNamesTryHTTPFirst() {
        XCTAssertEqual(strings("emby.local").first, "http://emby.local")
        XCTAssertEqual(strings("emby.local:8096").first, "http://emby.local:8096")
        XCTAssertEqual(strings("localhost:8096").first, "http://localhost:8096")
        XCTAssertEqual(strings("nas").first, "http://nas")
        XCTAssertEqual(strings("truenas.lan:9096").first, "http://truenas.lan:9096")
    }

    func testPublicDomainTriesHTTPSFirstThenHTTP() {
        XCTAssertEqual(strings("emby.doylerules.org"), ["https://emby.doylerules.org", "http://emby.doylerules.org"])
        XCTAssertEqual(strings("emby.example.com/emby"), ["https://emby.example.com/emby", "http://emby.example.com/emby"])
    }

    func testPublicDomainOnEmbyPortsTriesHTTPFirst() {
        XCTAssertEqual(strings("media.example.com:8096").first, "http://media.example.com:8096")
        XCTAssertEqual(strings("media.example.com:9096").first, "http://media.example.com:9096")
        XCTAssertEqual(strings("media.example.com:8920").first, "https://media.example.com:8920")
        XCTAssertEqual(strings("media.example.com:443").first, "https://media.example.com:443")
    }

    func testPublicIPLiteralTriesHTTPFirst() {
        XCTAssertEqual(strings("8.8.4.4:8096").first, "http://8.8.4.4:8096")
        XCTAssertEqual(strings("172.32.0.1").first, "http://172.32.0.1") // outside 172.16/12, but a bare IP: no TLS cert
    }

    func testExplicitSchemeIsRespectedExactly() {
        XCTAssertEqual(strings("https://192.168.1.244:9096"), ["https://192.168.1.244:9096"])
        XCTAssertEqual(strings("HTTP://Emby.Local:8096/"), ["http://Emby.Local:8096"])
        XCTAssertEqual(strings("http://emby.example.com"), ["http://emby.example.com"])
    }

    func testWhitespaceAndTrailingSlashesAreStripped() {
        XCTAssertEqual(strings("  192.168.1.244:9096/  ").first, "http://192.168.1.244:9096")
        XCTAssertEqual(strings("emby.example.com///").first, "https://emby.example.com")
    }

    func testInvalidInputProducesNoCandidates() {
        XCTAssertTrue(strings("").isEmpty)
        XCTAssertTrue(strings("   ").isEmpty)
        XCTAssertTrue(strings("ftp://server").isEmpty)
        XCTAssertTrue(strings("my server").isEmpty)
        XCTAssertTrue(strings("http://").isEmpty)
        XCTAssertTrue(strings("bad_host!name").isEmpty)
    }

    func testIPv6Literal() {
        XCTAssertEqual(strings("[fd00::1]:8096").first, "http://[fd00::1]:8096")
    }

    func testIsLocalHost() {
        XCTAssertTrue(ServerURLNormalizer.isLocalHost("192.168.2.210"))
        XCTAssertTrue(ServerURLNormalizer.isLocalHost("169.254.1.1"))
        XCTAssertTrue(ServerURLNormalizer.isLocalHost("172.31.255.255"))
        XCTAssertFalse(ServerURLNormalizer.isLocalHost("172.15.0.1"))
        XCTAssertFalse(ServerURLNormalizer.isLocalHost("emby.doylerules.org"))
        XCTAssertTrue(ServerURLNormalizer.isLocalHost("Emby.LOCAL"))
    }

    func testBestGuess() {
        XCTAssertEqual(ServerURLNormalizer.bestGuess(from: "192.168.1.244:9096")?.absoluteString, "http://192.168.1.244:9096")
        XCTAssertNil(ServerURLNormalizer.bestGuess(from: ""))
    }
}
