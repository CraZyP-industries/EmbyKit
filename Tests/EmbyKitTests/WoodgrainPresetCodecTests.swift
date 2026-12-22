import XCTest
@testable import EmbyKit

final class WoodgrainPresetCodecTests: XCTestCase {
    func testValidPresetImportAndRoundTrip() throws {
        let json = """
        {
          "schema": "rightbacktv.crt/1",
          "name": "Trinitron 1996",
          "scanlineIntensity": 0.78,
          "scanlineSharpness": 0.62,
          "normalizeEnergy": true,
          "beamMin": 0.6,
          "beamMax": 1.1,
          "maskStyle": "apertureGrille",
          "maskStrength": 0.5,
          "glowStrength": 0.22,
          "curvature": 0.02,
          "cornerDimming": 0.12,
          "rfNoiseStrength": 0.03,
          "gammaIn": 2.4,
          "gammaOut": 2.2
        }
        """

        let preset = try WoodgrainPresetCodec.decode(json)
        XCTAssertEqual(preset.schema, WoodgrainCustomPreset.supportedSchema)
        XCTAssertEqual(preset.name, "Trinitron 1996")
        XCTAssertEqual(preset.scanlineIntensity, 0.78, accuracy: 0.0001)
        XCTAssertEqual(preset.maskStyle, .apertureGrille)
        XCTAssertEqual(preset.curvature, 0.02, accuracy: 0.0001)

        let encoded = try WoodgrainPresetCodec.encode(preset)
        let roundTripped = try WoodgrainPresetCodec.decode(encoded)
        XCTAssertEqual(roundTripped, preset)
    }

    func testOutOfRangeValuesAreClamped() throws {
        let json = """
        {
          "schema": "rightbacktv.crt/1",
          "name": "   Extreme Preset\\nWith Newline   ",
          "scanlineIntensity": 99.0,
          "scanlineSharpness": -5.0,
          "beamMin": 0.01,
          "beamMax": 9.9,
          "maskStrength": 4.2,
          "glowStrength": 2.5,
          "curvature": 0.99,
          "cornerDimming": -1.0,
          "rfNoiseStrength": 1.5,
          "gammaIn": 0.1,
          "gammaOut": 9.0
        }
        """

        let preset = try WoodgrainPresetCodec.decode(json)
        XCTAssertEqual(preset.name, "Extreme PresetWith Newline")
        XCTAssertEqual(preset.scanlineIntensity, 1.0)
        XCTAssertEqual(preset.scanlineSharpness, 0.0)
        XCTAssertEqual(preset.beamMin, 0.25)
        XCTAssertEqual(preset.beamMax, 1.5)
        XCTAssertEqual(preset.maskStrength, 1.0)
        XCTAssertEqual(preset.glowStrength, 0.65)
        XCTAssertEqual(preset.curvature, 0.15)
        XCTAssertEqual(preset.cornerDimming, 0.0)
        XCTAssertEqual(preset.rfNoiseStrength, 0.25)
        XCTAssertEqual(preset.gammaIn, 1.8)
        XCTAssertEqual(preset.gammaOut, 2.6)
    }

    func testRejectsUnsupportedSchema() {
        let json = """
        {
          "schema": "rightbacktv.crt/99",
          "name": "Future"
        }
        """
        XCTAssertThrowsError(try WoodgrainPresetCodec.decode(json)) { error in
            XCTAssertEqual(error as? WoodgrainPresetCodecError, .unsupportedSchema("rightbacktv.crt/99"))
        }
    }

    func testRejectsOversizedPayload() {
        let oversized = Data(repeating: 0x20, count: WoodgrainPresetCodec.maxPayloadBytes + 1)
        XCTAssertThrowsError(try WoodgrainPresetCodec.decode(oversized)) { error in
            XCTAssertEqual(
                error as? WoodgrainPresetCodecError,
                .payloadTooLarge(bytes: WoodgrainPresetCodec.maxPayloadBytes + 1, maxBytes: WoodgrainPresetCodec.maxPayloadBytes)
            )
        }
    }

    func testRejectsEmptyAndMalformedJSON() {
        XCTAssertThrowsError(try WoodgrainPresetCodec.decode(Data())) { error in
            XCTAssertEqual(error as? WoodgrainPresetCodecError, .emptyPayload)
        }
        XCTAssertThrowsError(try WoodgrainPresetCodec.decode("{not-json")) { error in
            guard case .invalidJSON = error as? WoodgrainPresetCodecError else {
                return XCTFail("Expected invalidJSON error, got \(error)")
            }
        }
    }
}
