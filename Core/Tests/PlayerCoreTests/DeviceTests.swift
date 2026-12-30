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
        XCTAssertTrue(profile.writeWithResponse, file: file, line: line)
        for name in names {
            XCTAssertEqual(catalog.profile(advertisedName: name)?.id, id, name, file: file, line: line)
        }
    }

    // 同梱は仕様の 3 機器を含む（機器の追加で壊れないよう、件数は見ない）。
    func testBundledContainsSpecifiedProfiles() throws {
        let ids = Set(try DeviceCatalog.bundled().profiles.map { $0.id })
        XCTAssertTrue(ids.isSuperset(of: ["vorze-cyclone-sa", "vorze-ufo-sa", "vorze-ufo-tw"]), "\(ids)")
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
                       encoder: String = "vorze.rotate.single", params: String = "{\"deviceByte\":9}",
                       names: [String]? = nil, keepalive: String = "5", response: Bool? = nil) -> String {
        let nameList = (names ?? ["TEST-\(id)"]).map { "\"\($0)\"" }.joined(separator: ",")
        let responseField = response.map { ",\"writeWithResponse\":\($0)" } ?? ""
        return """
        {"id":"\(id)","displayName":"Test","advertisedNames":[\(nameList)],
         "serviceUUID":"00000000-0000-0000-0000-000000000001",
         "writeCharacteristicUUID":"00000000-0000-0000-0000-000000000002",
         "channelCount":\(channels),"encoder":"\(encoder)","params":\(params),"keepaliveSeconds":\(keepalive)\(responseField)}
        """
    }

    // catalog の検査を通らない定義は、json から直接 DeviceProfile にする。
    private func rawProfile(_ json: String) throws -> DeviceProfile {
        try JSONDecoder().decode(DeviceProfile.self, from: Data(json.utf8))
    }

    private func assertInvalidCatalog(_ entries: [String], _ message: String,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try makeCatalog(entries), message, file: file, line: line) { error in
            XCTAssertEqual(error as? DeviceError, .invalidCatalog, message, file: file, line: line)
            XCTAssertEqual((error as? DeviceError)?.code, "INVALID_CATALOG", message, file: file, line: line)
        }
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
        let profile = try rawProfile(entry(encoder: "none.such", response: true))
        assertDeviceError(.unknownEncoder("none.such"), code: "UNKNOWN_ENCODER") {
            _ = try EncoderRegistry.standard.encoder(for: profile)
        }
    }

    // params に deviceByte が無い（single と dual の両方）。
    func testMissingParam() throws {
        for (encoder, channels) in [("vorze.rotate.single", 1), ("vorze.rotate.dual", 2)] {
            let profile = try rawProfile(entry(channels: channels, encoder: encoder, params: "{}", response: true))
            assertDeviceError(.missingParam("deviceByte"), code: "MISSING_PARAM") {
                let built = try EncoderRegistry.standard.encoder(for: profile)
                _ = try built.encode(Array(repeating: rotate(10, true), count: channels))
            }
        }
    }

    // encoder は自分のチャンネル数を持ち、idle を並べると停止の byte になる。
    func testEncoderChannelCountAndIdleCommand() throws {
        let cases: [(String, Int, [UInt8])] = [
            ("CycSA", 1, [0x01, 0x01, 0x80]),
            ("UFOSA", 1, [0x02, 0x01, 0x80]),
            ("UFO-TW", 2, [0x05, 0x80, 0x80]),
        ]
        for (name, channels, stopBytes) in cases {
            let profile = try XCTUnwrap(DeviceCatalog.bundled().profile(advertisedName: name))
            let encoder = try EncoderRegistry.standard.encoder(for: profile)
            XCTAssertEqual(encoder.channelCount, channels, name)
            XCTAssertEqual(encoder.idleCommand, encoder.idleCommand.stopped, name)
            XCTAssertEqual(try encoder.encode(Array(repeating: encoder.idleCommand, count: channels)),
                           stopBytes, name)
        }
    }

    // 検査の試験の基準になる定義は読める（以下の試験は、ここから 1 点だけ変える）。
    func testBaselineEntriesAreValid() throws {
        XCTAssertNoThrow(try makeCatalog([entry()]))
        XCTAssertNoThrow(try makeCatalog([entry(channels: 2, encoder: "vorze.rotate.dual")]))
        XCTAssertNoThrow(try makeCatalog([entry(id: "one"), entry(id: "two")]))
    }

    // encoder の registry を渡して読める。
    func testCatalogAcceptsEncoderRegistryArgument() throws {
        let json = Data("[\(entry())]".utf8)
        let catalog = try DeviceCatalog(json: json, encoders: .standard)
        XCTAssertNotNil(catalog.profile(id: "test-device"))
    }

    // writeWithResponse は、無ければ true、書けばその値。
    func testWriteWithResponse() throws {
        for (written, expected) in [(nil, true), (true, true), (false, false)] as [(Bool?, Bool)] {
            let catalog = try makeCatalog([entry(response: written)])
            let profile = try XCTUnwrap(catalog.profile(id: "test-device"))
            XCTAssertEqual(profile.writeWithResponse, expected, "\(String(describing: written))")
        }
    }

    // 読込の検査: 未知の encoder。
    func testCatalogRejectsUnknownEncoder() {
        assertInvalidCatalog([entry(encoder: "none.such")], "unknown encoder")
    }

    // 読込の検査: params の不足。
    func testCatalogRejectsMissingParam() {
        assertInvalidCatalog([entry(params: "{}")], "single")
        assertInvalidCatalog([entry(channels: 2, encoder: "vorze.rotate.dual", params: "{}")], "dual")
    }

    // 読込の検査: deviceByte は 1 byte（0...255）。
    func testCatalogChecksDeviceByteRange() throws {
        for value in [-1, 256] {
            assertInvalidCatalog([entry(params: "{\"deviceByte\":\(value)}")], "single \(value)")
            assertInvalidCatalog([entry(channels: 2, encoder: "vorze.rotate.dual",
                                        params: "{\"deviceByte\":\(value)}")], "dual \(value)")
        }
        for (value, byte) in [(0, 0x00), (255, 0xFF)] as [(Int, UInt8)] {
            let catalog = try makeCatalog([entry(params: "{\"deviceByte\":\(value)}")])
            let profile = try XCTUnwrap(catalog.profile(id: "test-device"))
            XCTAssertEqual(try EncoderRegistry.standard.encoder(for: profile).encode([rotate(0, false)]),
                           [byte, 0x01, 0x80], "\(value)")
        }
    }

    // 読込の検査: channelCount が encoder と違う。
    func testCatalogRejectsChannelCountMismatch() {
        for channels in [0, 2] {
            assertInvalidCatalog([entry(channels: channels)], "single \(channels)")
        }
        for channels in [1, 3] {
            assertInvalidCatalog([entry(channels: channels, encoder: "vorze.rotate.dual")], "dual \(channels)")
        }
    }

    // 読込の検査: keepaliveSeconds は 0 より大きい。
    func testCatalogChecksKeepalive() throws {
        assertInvalidCatalog([entry(keepalive: "0")], "zero")
        assertInvalidCatalog([entry(keepalive: "-1")], "negative")
        XCTAssertNoThrow(try makeCatalog([entry(keepalive: "0.001")]))
    }

    // 読込の検査: advertisedNames が空。
    func testCatalogRejectsEmptyAdvertisedNames() {
        assertInvalidCatalog([entry(names: [])], "empty names")
    }

    // 読込の検査: id の重複（名前が違っても）。
    func testCatalogRejectsDuplicateID() {
        assertInvalidCatalog([entry(names: ["TEST-A"]), entry(names: ["TEST-B"])], "duplicate id")
    }

    // 読込の検査: 1 件でも誤りがあれば全体が失敗。
    func testOneBadEntryRejectsWholeCatalog() {
        assertInvalidCatalog([entry(id: "good"), entry(id: "bad", keepalive: "0")], "bad is last")
        assertInvalidCatalog([entry(id: "bad", encoder: "none.such"), entry(id: "good")], "bad is first")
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
