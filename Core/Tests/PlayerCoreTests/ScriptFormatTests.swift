import PlayerCore
import XCTest

// 仕様 §2（停止命令）と §3（形式）。
final class ScriptFormatTests: XCTestCase {
    private let registry = ScriptFormatRegistry.standard

    // 停止は速さ 0・反時計回り。
    func testStoppedIsZeroSpeedCounterclockwise() {
        XCTAssertEqual(rotate(100, true).stopped, rotate(0, false))
        XCTAssertEqual(rotate(1, false).stopped, rotate(0, false))
        XCTAssertEqual(rotate(0, true).stopped, rotate(0, false))
    }

    // standard は 2 形式だけ。
    func testStandardContainsExactlyTwoFormats() {
        XCTAssertEqual(registry.all.count, 2)
        XCTAssertEqual(Set(registry.all.map { $0.id }), ["A10CycloneSA_UFOSA", "UFO_TW"])
    }

    // サイクロン形式の属性。
    func testCycloneFormatAttributes() throws {
        let format = try XCTUnwrap(registry.format(id: "A10CycloneSA_UFOSA"))
        XCTAssertEqual(format.id, "A10CycloneSA_UFOSA")
        XCTAssertEqual(format.columnCount, 3)
        XCTAssertEqual(format.timeUnit, 0.1, accuracy: 1e-12)
        XCTAssertEqual(format.channelCount, 1)
    }

    // UFO_TW 形式の属性。
    func testTWFormatAttributes() throws {
        let format = try XCTUnwrap(registry.format(id: "UFO_TW"))
        XCTAssertEqual(format.id, "UFO_TW")
        XCTAssertEqual(format.columnCount, 5)
        XCTAssertEqual(format.timeUnit, 0.1, accuracy: 1e-12)
        XCTAssertEqual(format.channelCount, 2)
    }

    // id の完全一致だけ引ける。
    func testFormatByUnknownIDIsNil() {
        XCTAssertNil(registry.format(id: "unknown"))
        XCTAssertNil(registry.format(id: "ufo_tw"))
        XCTAssertNil(registry.format(id: ""))
    }

    // 列数 3 と 5 は自動判定できる。
    func testDetectByColumnCount() {
        XCTAssertEqual(registry.detect(columnCount: 3)?.id, "A10CycloneSA_UFOSA")
        XCTAssertEqual(registry.detect(columnCount: 5)?.id, "UFO_TW")
    }

    // 一致しない列数は nil。
    func testDetectUnmatchedColumnCountIsNil() {
        for count in [0, 1, 2, 4, 6] {
            XCTAssertNil(registry.detect(columnCount: count), "columnCount \(count)")
        }
    }

    // 同じ列数の形式が 2 つある時は決めない。
    func testDetectAmbiguousColumnCountIsNil() throws {
        let cyclone = try XCTUnwrap(registry.format(id: "A10CycloneSA_UFOSA"))
        let custom = ScriptFormatRegistry([cyclone, cyclone])
        XCTAssertNil(custom.detect(columnCount: 3))
    }

    // init に渡した形式だけを持つ。
    func testCustomRegistryHoldsOnlyGivenFormats() throws {
        let tw = try XCTUnwrap(registry.format(id: "UFO_TW"))
        let custom = ScriptFormatRegistry([tw])
        XCTAssertEqual(custom.all.map { $0.id }, ["UFO_TW"])
        XCTAssertNil(custom.format(id: "A10CycloneSA_UFOSA"))
        XCTAssertNil(custom.detect(columnCount: 3))
    }

    // 向き 1 は時計回り、0 は反時計回り。速さは端の 0 と 100 を含む。
    func testCycloneDecodeValidValues() throws {
        let format = try XCTUnwrap(registry.format(id: "A10CycloneSA_UFOSA"))
        XCTAssertEqual(format.decode([1, 50]), [rotate(50, true)])
        XCTAssertEqual(format.decode([0, 50]), [rotate(50, false)])
        XCTAssertEqual(format.decode([1, 0]), [rotate(0, true)])
        XCTAssertEqual(format.decode([0, 100]), [rotate(100, false)])
    }

    // 向き・速さの範囲外と小数は nil。
    func testCycloneDecodeOutOfRangeIsNil() throws {
        let format = try XCTUnwrap(registry.format(id: "A10CycloneSA_UFOSA"))
        XCTAssertNil(format.decode([2, 50]))
        XCTAssertNil(format.decode([-1, 50]))
        XCTAssertNil(format.decode([0.5, 50]))
        XCTAssertNil(format.decode([1, 101]))
        XCTAssertNil(format.decode([1, -1]))
        XCTAssertNil(format.decode([1, 50.5]))
        XCTAssertNil(format.decode([1, 100.5]))
    }

    // TW は左、右の順。
    func testTWDecodeLeftThenRight() throws {
        let format = try XCTUnwrap(registry.format(id: "UFO_TW"))
        XCTAssertEqual(format.decode([1, 100, 0, 1]), [rotate(100, true), rotate(1, false)])
    }

    // TW は片側だけ範囲外でも nil。
    func testTWDecodeOutOfRangeOnEitherSideIsNil() throws {
        let format = try XCTUnwrap(registry.format(id: "UFO_TW"))
        XCTAssertNil(format.decode([2, 50, 1, 50]))
        XCTAssertNil(format.decode([1, 101, 1, 50]))
        XCTAssertNil(format.decode([1, 50, 2, 50]))
        XCTAssertNil(format.decode([1, 50, 1, 101]))
        XCTAssertNil(format.decode([1, 50, 1, -1]))
        XCTAssertNil(format.decode([1, 50, 1, 50.5]))
    }
}
