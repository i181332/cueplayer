import Foundation
import PlayerCore
import XCTest

// 仕様 §6（機器の定義と byte 化）。
final class DeviceCatalogTests: XCTestCase {
    private let service = "40ee1111-63ec-4b7f-8ce7-712efd55b90e"
    private let write = "40ee2222-63ec-4b7f-8ce7-712efd55b90e"

    private func assertProfile(_ id: String, names: [String], channels: Int, encoder: String, deviceByte: Int,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let catalog = try DeviceCatalog.bundled()
        let profile = try XCTUnwrap(catalog.profile(id: id), file: file, line: line)
        XCTAssertEqual(profile.id, id, file: file, line: line)
        XCTAssertEqual(Set(profile.advertisedNames), Set(names), file: file, line: line)
        XCTAssertEqual(profile.channelCount, channels, file: file, line: line)
        XCTAssertEqual(profile.encoder, encoder, file: file, line: line)
        XCTAssertEqual(profile.params, ["deviceByte": deviceByte], file: file, line: line)
        XCTAssertEqual(profile.serviceUUID.lowercased(), service, file: file, line: line)
        XCTAssertEqual(profile.writeCharacteristicUUID.lowercased(), write, file: file, line: line)
        XCTAssertEqual(profile.keepaliveSeconds, 5, accuracy: 1e-9, file: file, line: line)
        for name in names {
            XCTAssertEqual(catalog.profile(advertisedName: name)?.id, id, name, file: file, line: line)
        }
    }

    // 同梱の機器は 3 つ。
    func testBundledHasThreeProfiles() throws {
        let catalog = try DeviceCatalog.bundled()
        XCTAssertEqual(Set(catalog.profiles.map { $0.id }),
                       ["vorze-cyclone-sa", "vorze-ufo-sa", "vorze-ufo-tw"])
        XCTAssertEqual(catalog.profiles.count, 3)
    }

    // サイクロンSA の定義。
    func testBundledCycloneSA() throws {
        try assertProfile("vorze-cyclone-sa", names: ["CycSA"], channels: 1,
                          encoder: "vorze.rotate.single", deviceByte: 1)
    }

    // UFO SA の定義。
    func testBundledUFOSA() throws {
        try assertProfile("vorze-ufo-sa", names: ["UFOSA"], channels: 1,
                          encoder: "vorze.rotate.single", deviceByte: 2)
    }

    // UFO TW の定義。末尾空白の名前も引ける。
    func testBundledUFOTW() throws {
        try assertProfile("vorze-ufo-tw", names: ["UFO-TW", "UFO-", "UFO "], channels: 2,
                          encoder: "vorze.rotate.dual", deviceByte: 5)
    }

    // 名前は完全一致。
    func testAdvertisedNameRequiresExactMatch() throws {
        let catalog = try DeviceCatalog.bundled()
        for name in ["ufo-tw", "UFO", "UFO  ", " UFO-TW", "UFO-TW ", "cycsa", "CycSA ", "UFO-T", ""] {
            XCTAssertNil(catalog.profile(advertisedName: name), "[\(name)]")
        }
    }

    // 未知の id は nil。
    func testUnknownProfileID() throws {
        XCTAssertNil(try DeviceCatalog.bundled().profile(id: "vorze-unknown"))
    }

    // 壊れた json・型違い・項目不足は INVALID_CATALOG。
    func testInvalidCatalogJSON() {
        for text in ["", "not json", "[{", "[{\"id\":\"x\"}]", "[1]"] {
            XCTAssertThrowsError(try DeviceCatalog(json: Data(text.utf8)), "[\(text)]") { error in
                XCTAssertEqual(error as? DeviceError, .invalidCatalog, "[\(text)]")
                XCTAssertEqual((error as? DeviceError)?.code, "INVALID_CATALOG", "[\(text)]")
            }
        }
    }
}

final class CommandEncoderTests: XCTestCase {
    private func encode(_ deviceName: String, _ commands: [ActuatorCommand]) throws -> [UInt8] {
        let profile = try XCTUnwrap(DeviceCatalog.bundled().profile(advertisedName: deviceName))
        return try EncoderRegistry.standard.encoder(for: profile).encode(commands)
    }

    // 作り物の機器 1 件分。仕様に無いため、json の最上位は DeviceProfile の配列と解釈する。
    private func entry(id: String = "test-device", channels: Int = 1,
                       encoder: String = "vorze.rotate.single", params: String = "{\"deviceByte\":9}") -> String {
        """
        {"id":"\(id)","displayName":"Test","advertisedNames":["TEST-\(id)"],
         "serviceUUID":"00000000-0000-0000-0000-000000000001",
         "writeCharacteristicUUID":"00000000-0000-0000-0000-000000000002",
         "channelCount":\(channels),"encoder":"\(encoder)","params":\(params),"keepaliveSeconds":5}
        """
    }

    private func makeCatalog(_ entries: [String]) throws -> DeviceCatalog {
        try DeviceCatalog(json: Data("[\(entries.joined(separator: ","))]".utf8))
    }

    private func assertDeviceError(_ expected: DeviceError, code: String,
                                   file: StaticString = #filePath, line: UInt = #line,
                                   _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? DeviceError, expected, file: file, line: line)
            XCTAssertEqual((error as? DeviceError)?.code, code, file: file, line: line)
        }
    }

    // 照合する値: 停止。
    func testStopBytes() throws {
        let stop = rotate(0, false)
        XCTAssertEqual(try encode("CycSA", [stop]), [0x01, 0x01, 0x80])
        XCTAssertEqual(try encode("UFOSA", [stop]), [0x02, 0x01, 0x80])
        XCTAssertEqual(try encode("UFO-TW", [stop, stop]), [0x05, 0x80, 0x80])
    }

    // 照合する値: 時計回り 50・反時計回り 50。
    func testHalfSpeedBytes() throws {
        XCTAssertEqual(try encode("CycSA", [rotate(50, true)]), [0x01, 0x01, 0xB2])
        XCTAssertEqual(try encode("CycSA", [rotate(50, false)]), [0x01, 0x01, 0x32])
    }

    // 照合する値: TW の左=時計回り 100・右=反時計回り 1。
    func testDualBytes() throws {
        XCTAssertEqual(try encode("UFO-TW", [rotate(100, true), rotate(1, false)]), [0x05, 0xE3, 0x01])
        XCTAssertEqual(try encode("UFO ", [rotate(1, false), rotate(100, true)]), [0x05, 0x01, 0xE3])
    }

    // 速さ 0 は向きに関係なく 0x80。
    func testZeroSpeedIgnoresDirection() throws {
        XCTAssertEqual(try encode("CycSA", [rotate(0, true)]), [0x01, 0x01, 0x80])
        XCTAssertEqual(try encode("CycSA", [rotate(0, false)]), [0x01, 0x01, 0x80])
        XCTAssertEqual(try encode("UFO-TW", [rotate(0, true), rotate(0, false)]), [0x05, 0x80, 0x80])
    }

    // 端: 1・99・100（99 扱い）。
    func testSpeedEdges() throws {
        XCTAssertEqual(try encode("CycSA", [rotate(1, true)]), [0x01, 0x01, 0x81])
        XCTAssertEqual(try encode("CycSA", [rotate(1, false)]), [0x01, 0x01, 0x01])
        for speed in [99, 100] {
            XCTAssertEqual(try encode("CycSA", [rotate(speed, true)]), [0x01, 0x01, 0xE3], "\(speed)")
            XCTAssertEqual(try encode("CycSA", [rotate(speed, false)]), [0x01, 0x01, 0x63], "\(speed)")
        }
    }

    // 範囲外は丸め、向きの bit を壊さない。
    func testOutOfRangeSpeedIsClamped() throws {
        XCTAssertEqual(try encode("CycSA", [rotate(150, true)]), [0x01, 0x01, 0xE3])
        XCTAssertEqual(try encode("CycSA", [rotate(150, false)]), [0x01, 0x01, 0x63])
        XCTAssertEqual(try encode("CycSA", [rotate(-5, true)]), [0x01, 0x01, 0x80])
        XCTAssertEqual(try encode("CycSA", [rotate(-5, false)]), [0x01, 0x01, 0x80])
        XCTAssertEqual(try encode("UFO-TW", [rotate(1000, false), rotate(-1000, true)]), [0x05, 0x63, 0x80])
    }

    // single は命令 1 つだけ。
    func testSingleChannelMismatch() {
        for count in [0, 2] {
            assertDeviceError(.channelMismatch(expected: 1, found: count), code: "CHANNEL_MISMATCH") {
                _ = try encode("CycSA", Array(repeating: rotate(10, true), count: count))
            }
        }
    }

    // dual は命令 2 つだけ。
    func testDualChannelMismatch() {
        for count in [1, 3] {
            assertDeviceError(.channelMismatch(expected: 2, found: count), code: "CHANNEL_MISMATCH") {
                _ = try encode("UFO-TW", Array(repeating: rotate(10, true), count: count))
            }
        }
    }

    // 未知の encoder。
    func testUnknownEncoder() throws {
        let catalog = try makeCatalog([entry(encoder: "none.such")])
        let profile = try XCTUnwrap(catalog.profile(id: "test-device"))
        assertDeviceError(.unknownEncoder("none.such"), code: "UNKNOWN_ENCODER") {
            _ = try EncoderRegistry.standard.encoder(for: profile)
        }
    }

    // params に deviceByte が無い（single と dual の両方）。
    func testMissingParam() throws {
        for (encoder, channels) in [("vorze.rotate.single", 1), ("vorze.rotate.dual", 2)] {
            let catalog = try makeCatalog([entry(channels: channels, encoder: encoder, params: "{}")])
            let profile = try XCTUnwrap(catalog.profile(id: "test-device"))
            assertDeviceError(.missingParam("deviceByte"), code: "MISSING_PARAM") {
                let built = try EncoderRegistry.standard.encoder(for: profile)
                _ = try built.encode(Array(repeating: rotate(10, true), count: channels))
            }
        }
    }

    // UNSUPPORTED_COMMAND は起こせる命令がまだ無いのでコードだけ確かめる。
    func testUnsupportedCommandCode() {
        XCTAssertEqual(DeviceError.unsupportedCommand.code, "UNSUPPORTED_COMMAND")
    }

    // 拡張性: 同じ系統は json に 1 件足すだけで encoder が引ける。
    func testAddingDeviceByJSONOnly() throws {
        let catalog = try makeCatalog([
            entry(id: "new-single", params: "{\"deviceByte\":9}"),
            entry(id: "new-dual", channels: 2, encoder: "vorze.rotate.dual", params: "{\"deviceByte\":10}"),
        ])
        XCTAssertEqual(catalog.profiles.count, 2)
        let single = try XCTUnwrap(catalog.profile(advertisedName: "TEST-new-single"))
        XCTAssertEqual(try EncoderRegistry.standard.encoder(for: single).encode([rotate(50, true)]),
                       [0x09, 0x01, 0xB2])
        let dual = try XCTUnwrap(catalog.profile(advertisedName: "TEST-new-dual"))
        XCTAssertEqual(try EncoderRegistry.standard.encoder(for: dual).encode([rotate(50, true), rotate(50, false)]),
                       [0x0A, 0xB2, 0x32])
    }
}
