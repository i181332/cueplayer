import Foundation
import PlayerCore
import XCTest

// 仕様 §4（読込）。
final class ScriptParserTests: XCTestCase {
    private let cycloneID = "A10CycloneSA_UFOSA"

    private func parse(_ data: Data, _ formatID: String? = nil) throws -> ParseReport {
        try ScriptParser.parse(data, formatID: formatID)
    }

    // その時刻で有効な行（time <= t の最後）の命令。
    private func commands(at time: Double, _ script: Script) -> [ActuatorCommand]? {
        script.rows.last { $0.time <= time + 1e-9 }?.commands
    }

    private func assertTimes(_ script: Script, _ expected: [Double],
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(script.rows.count, expected.count, file: file, line: line)
        for (row, time) in zip(script.rows, expected) {
            XCTAssertEqual(row.time, time, accuracy: 1e-9, file: file, line: line)
        }
    }

    private func assertError(_ data: Data, formatID: String?, _ expected: ScriptError, code: String,
                             registry: ScriptFormatRegistry = .standard,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(
            try ScriptParser.parse(data, formatID: formatID, registry: registry),
            file: file, line: line
        ) { error in
            XCTAssertEqual(error as? ScriptError, expected, file: file, line: line)
            XCTAssertEqual((error as? ScriptError)?.code, code, file: file, line: line)
        }
    }

    // 規則1: BOM を除く。最初の行が失われない。
    func testBOMIsStripped() throws {
        let data = try fixture("cyclone_bom")
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        let report = try parse(data)
        XCTAssertEqual(report.skippedLines, [])
        let first = try XCTUnwrap(report.script.rows.first)
        XCTAssertEqual(first.time, 12.5, accuracy: 1e-9)
        XCTAssertEqual(first.commands, [rotate(30, true)])
    }

    // 規則1: BOM + CRLF。
    func testCRLFWithBOM() throws {
        let report = try parse(crlf(try fixture("cyclone_bom")))
        XCTAssertEqual(report.skippedLines, [])
        XCTAssertEqual(commands(at: 12.5, report.script), [rotate(30, true)])
        XCTAssertEqual(commands(at: 20, report.script), [rotate(100, false)])
        XCTAssertEqual(commands(at: 30, report.script), [rotate(0, true)])
    }

    // 規則1: BOM なし・末尾改行なしでも最後の行を読む。
    func testNoFinalNewline() throws {
        let data = try fixture("cyclone_no_final_newline")
        XCTAssertNotEqual(data.last, 0x0A)
        for input in [data, crlf(data)] {
            let report = try parse(input)
            XCTAssertEqual(report.skippedLines, [])
            assertTimes(report.script, [0, 1, 2])
            XCTAssertEqual(report.script.rows.last?.commands, [rotate(0, false)])
        }
    }

    // 規則1: 空行・空白だけの行は skipped に数えない。行番号は空行も含めて数える。
    func testBlankLinesAreNotSkippedLines() throws {
        let data = try fixture("with_header")
        for input in [data, crlf(data)] {
            let report = try parse(input)
            XCTAssertEqual(report.skippedLines, [1])
            assertTimes(report.script, [1, 2, 3])
        }
    }

    // 規則1: 空行の後の壊れた行の番号は物理行番号。
    func testSkippedLineNumberCountsBlankLines() throws {
        let report = try parse(csv("10,1,20\n\n  \nbad,1,20\n20,1,0\n"))
        XCTAssertEqual(report.skippedLines, [4])
    }

    // 規則2: 各列の前後の空白を除く。
    func testColumnsAreTrimmed() throws {
        let report = try parse(try fixture("with_header"))
        XCTAssertEqual(commands(at: 2, report.script), [rotate(30, false)])
    }

    // 規則2: 小数点は "."。時刻の小数も読める。
    func testDecimalPointInTime() throws {
        let report = try parse(csv("12.5,1,20\n"))
        assertTimes(report.script, [1.25])
    }

    // 規則3: 見出し行は飛ばして skipped に入れる。自動判定は基準の行で行う。
    func testHeaderLineIsSkipped() throws {
        let report = try parse(try fixture("with_header"))
        XCTAssertEqual(report.skippedLines, [1])
        XCTAssertEqual(report.script.formatID, cycloneID)
        XCTAssertTrue(report.detected)
    }

    // 規則4: nil なら 3 列はサイクロンと判定し detected は true。
    func testDetectsCyclone() throws {
        let report = try parse(try fixture("cyclone_bom"))
        XCTAssertEqual(report.script.formatID, cycloneID)
        XCTAssertEqual(report.script.channelCount, 1)
        XCTAssertTrue(report.detected)
    }

    // 規則4: 5 列は UFO_TW と判定する。1/10 秒が秒になる。
    func testDetectsTW() throws {
        let report = try parse(try fixture("tw"))
        XCTAssertEqual(report.script.formatID, "UFO_TW")
        XCTAssertEqual(report.script.channelCount, 2)
        XCTAssertTrue(report.detected)
        XCTAssertEqual(report.skippedLines, [])
        XCTAssertEqual(commands(at: 0.5, report.script), [rotate(100, true), rotate(1, false)])
        XCTAssertEqual(commands(at: 4, report.script), [rotate(0, true), rotate(0, false)])
    }

    // 規則4: formatID 指定で列数が合えば detected は false。
    func testExplicitFormatIsNotDetected() throws {
        let report = try parse(try fixture("tw"), "UFO_TW")
        XCTAssertEqual(report.script.formatID, "UFO_TW")
        XCTAssertFalse(report.detected)
    }

    // 規則4: 自動判定できない列数。
    func testUndetectableColumnCount() {
        assertError(csv("10,1,20,0\n"), formatID: nil,
                    .undetectable(columnCount: 4), code: "UNDETECTABLE_FORMAT")
        assertError(csv("time,speed\n10,1\n"), formatID: nil,
                    .undetectable(columnCount: 2), code: "UNDETECTABLE_FORMAT")
    }

    // 規則4: 指定した形式と基準の行の列数が違う。
    func testColumnMismatch() throws {
        assertError(try fixture("tw"), formatID: cycloneID,
                    .columnMismatch(expected: 3, found: 5), code: "COLUMN_MISMATCH")
        assertError(try fixture("cyclone_bom"), formatID: "UFO_TW",
                    .columnMismatch(expected: 5, found: 3), code: "COLUMN_MISMATCH")
    }

    // 規則4: 列数の比較は見出しではなく基準の行で行う。
    func testColumnMismatchUsesFirstDataRow() {
        assertError(csv("a,b,c\n10,1,20,0,30\n"), formatID: cycloneID,
                    .columnMismatch(expected: 3, found: 5), code: "COLUMN_MISMATCH")
    }

    // 規則4: 未知の id。
    func testUnknownFormat() throws {
        assertError(try fixture("cyclone_bom"), formatID: "nope",
                    .unknownFormat, code: "UNKNOWN_FORMAT")
    }

    // 規則4: 渡した registry だけを使う。
    func testUsesGivenRegistry() throws {
        let tw = try XCTUnwrap(ScriptFormatRegistry.standard.format(id: "UFO_TW"))
        let registry = ScriptFormatRegistry([tw])
        assertError(try fixture("cyclone_bom"), formatID: cycloneID,
                    .unknownFormat, code: "UNKNOWN_FORMAT", registry: registry)
        assertError(try fixture("cyclone_bom"), formatID: nil,
                    .undetectable(columnCount: 3), code: "UNDETECTABLE_FORMAT", registry: registry)
    }

    // 規則5: 列数違い・数値でない値・decode が nil の行は飛ばして行番号を残す。
    func testInvalidRowsAreSkippedWithLineNumbers() throws {
        let data = try fixture("mixed_columns")
        for input in [data, crlf(data)] {
            let report = try parse(input)
            XCTAssertEqual(report.skippedLines, [2, 3, 4, 5, 6, 7, 8])
            assertTimes(report.script, [1, 8])
        }
    }

    // 規則5: 空の列は数値でないので飛ばす。
    func testEmptyColumnIsSkipped() throws {
        let report = try parse(csv("10,1,20\n20,,30\n30,1,0\n"))
        XCTAssertEqual(report.skippedLines, [2])
        assertTimes(report.script, [1, 3])
    }

    // 規則6: time の昇順に並べる。
    func testRowsAreSortedByTime() throws {
        let report = try parse(try fixture("unordered"))
        let times = report.script.rows.map { $0.time }
        XCTAssertEqual(times, times.sorted())
        XCTAssertEqual(commands(at: 1, report.script), [rotate(5, true)])
        XCTAssertEqual(commands(at: 3, report.script), [rotate(0, true)])
    }

    // 規則6: 同じ時刻は後の行が有効（隣り合う組）。
    func testDuplicateTimeLaterRowWinsAdjacent() throws {
        let report = try parse(try fixture("cyclone_bom"))
        XCTAssertEqual(commands(at: 25, report.script), [rotate(70, false)])
    }

    // 規則6: 同じ時刻は後の行が有効（離れた組でも安定に並ぶ）。
    func testDuplicateTimeLaterRowWinsApart() throws {
        let report = try parse(try fixture("unordered"))
        XCTAssertEqual(commands(at: 2, report.script), [rotate(22, false)])
    }

    // 規則6: TW の同時刻も後の行。
    func testDuplicateTimeInTW() throws {
        let report = try parse(try fixture("tw"))
        XCTAssertEqual(commands(at: 1.5, report.script), [rotate(60, true), rotate(80, false)])
    }

    // 規則6: 後の同時刻の行が無効なら前の行が残る。
    func testInvalidDuplicateDoesNotOverride() throws {
        let report = try parse(csv("10,1,20\n10,1,101\n"))
        XCTAssertEqual(report.skippedLines, [2])
        XCTAssertEqual(commands(at: 1, report.script), [rotate(20, true)])
    }

    // 規則7: 空の file（formatID 指定）。
    func testEmptyFileWithFormatID() throws {
        let data = try fixture("empty")
        XCTAssertTrue(data.isEmpty)
        assertError(data, formatID: cycloneID, .emptyScript, code: "EMPTY_SCRIPT")
    }

    // 規則7: 空の file（自動判定）。データ行が無いので EMPTY_SCRIPT と解釈。
    func testEmptyFileWithoutFormatID() throws {
        assertError(try fixture("empty"), formatID: nil, .emptyScript, code: "EMPTY_SCRIPT")
    }

    // 規則7: 見出しと空行だけ。
    func testHeaderOnlyIsEmpty() {
        assertError(csv("time,direction,speed\n\n"), formatID: cycloneID,
                    .emptyScript, code: "EMPTY_SCRIPT")
    }

    // 規則7: 全行の decode が nil。
    func testAllRowsOutOfRangeIsEmpty() {
        assertError(csv("10,2,20\n20,1,101\n"), formatID: nil, .emptyScript, code: "EMPTY_SCRIPT")
    }

    // 規則7: 有効な行が 1 つあれば通る。
    func testSingleValidRow() throws {
        let report = try parse(csv("125,1,100"))
        assertTimes(report.script, [12.5])
        XCTAssertEqual(report.script.rows.first?.commands, [rotate(100, true)])
    }

    // 規則4: 数字で始まる 1 列の見出しがあっても、基準の行（3 列）で判定する。
    func testNumericHeaderIsNotTheReferenceRow() throws {
        for formatID in [nil, cycloneID] as [String?] {
            let report = try parse(csv("1\n10,1,20\n20,1,0\n"), formatID)
            XCTAssertEqual(report.script.formatID, cycloneID)
            XCTAssertEqual(report.detected, formatID == nil)
            XCTAssertEqual(report.skippedLines, [1])
            assertTimes(report.script, [1, 2])
        }
    }

    // 規則4: formatID の形式と基準の行の列数が違えば、found は基準の行の列数。
    func testColumnMismatchFoundIsReferenceRow() {
        assertError(csv("1\n10,1,20\n20,1,0\n"), formatID: "UFO_TW",
                    .columnMismatch(expected: 5, found: 3), code: "COLUMN_MISMATCH")
    }

    // 規則4: 基準の行は registry のどれかの形式に合う行（指定した形式に合う行を探し直さない）。
    func testReferenceRowMayBelongToAnotherFormat() {
        assertError(csv("10,1,20,0,30\n20,1,30\n"), formatID: cycloneID,
                    .columnMismatch(expected: 3, found: 5), code: "COLUMN_MISMATCH")
    }

    // 規則4: 基準の行は渡した registry で決まる。
    func testReferenceRowUsesGivenRegistry() throws {
        let tw = try XCTUnwrap(ScriptFormatRegistry.standard.format(id: "UFO_TW"))
        let report = try ScriptParser.parse(csv("10,1,20\n20,1,20,0,30\n"), formatID: nil,
                                            registry: ScriptFormatRegistry([tw]))
        XCTAssertEqual(report.script.formatID, "UFO_TW")
        XCTAssertEqual(report.skippedLines, [1])
        assertTimes(report.script, [2])
    }

    // 規則4: 基準の行が無ければ、undetectable の列数は最初のデータ行の列数。
    func testUndetectableReportsFirstDataRow() {
        assertError(csv("1\n10,1,20,0\n"), formatID: nil,
                    .undetectable(columnCount: 1), code: "UNDETECTABLE_FORMAT")
    }

    // 規則4: 基準の行が無ければ、columnMismatch の found は最初のデータ行の列数。
    func testColumnMismatchWithoutReferenceRow() {
        assertError(csv("1\n10,1,20,0\n"), formatID: cycloneID,
                    .columnMismatch(expected: 3, found: 1), code: "COLUMN_MISMATCH")
    }

    // §3 と規則4: 同じ列数の形式は、登録の順で最初の物で読む。
    func testParserUsesFirstRegisteredFormat() throws {
        let cyclone = try XCTUnwrap(ScriptFormatRegistry.standard.format(id: cycloneID))
        let extra = ScriptFormat(id: "test_three", displayName: "Test", columnCount: 3,
                                 timeUnit: 1, channelCount: 1, decode: { _ in [.rotate(speed: 1, clockwise: true)] })
        let data = csv("10,1,20\n")
        let appended = try ScriptParser.parse(data, formatID: nil, registry: ScriptFormatRegistry([cyclone, extra]))
        XCTAssertEqual(appended.script.formatID, cycloneID)
        let prepended = try ScriptParser.parse(data, formatID: nil, registry: ScriptFormatRegistry([extra, cyclone]))
        XCTAssertEqual(prepended.script.formatID, "test_three")
        assertTimes(prepended.script, [10])
    }

    // 規則1: 不正な UTF-8 を含む行だけ飛ばし、他は読む（時刻の列でも値の列でも）。
    func testInvalidUTF8LineIsSkipped() throws {
        var bytes = Array("10,1,20\n".utf8)
        bytes += [0xFF] + Array(",1,30\n".utf8)
        bytes += Array("20,1,".utf8) + [0xFF] + Array("\n".utf8)
        bytes += Array("30,1,0\n".utf8)
        let data = Data(bytes)
        for input in [data, crlf(data)] {
            let report = try parse(input)
            XCTAssertEqual(report.skippedLines, [2, 3])
            assertTimes(report.script, [1, 3])
        }
    }

    // 規則3: 時刻が負・nan・無限大の行は飛ばす。0 は有効。
    func testNegativeAndNonFiniteTimesAreSkipped() throws {
        let report = try parse(csv("10,1,20\n-1,1,30\nnan,1,40\ninf,1,50\n-inf,1,60\n-0.5,1,70\n0,1,0\n"))
        XCTAssertEqual(report.skippedLines, [2, 3, 4, 5, 6])
        assertTimes(report.script, [0, 1])
    }

    // 規則0: 有効なデータ行が無ければ、未知の formatID でも EMPTY_SCRIPT。
    func testEmptyWinsOverUnknownFormat() throws {
        for data in [try fixture("empty"), csv("\n  \n"), csv("time,direction,speed\n")] {
            assertError(data, formatID: "nope", .emptyScript, code: "EMPTY_SCRIPT")
        }
    }
}
