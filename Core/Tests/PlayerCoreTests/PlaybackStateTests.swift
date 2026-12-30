import Foundation
import PlayerCore
import XCTest

// 仕様 §5（時刻から状態へ）。
final class ScriptCursorTests: XCTestCase {
    private func makeScript(_ text: String) throws -> Script {
        try ScriptParser.parse(csv(text), formatID: "A10CycloneSA_UFOSA").script
    }

    // 最初の行より前は nil。ちょうどは含む。
    func testBeforeAndAtFirstRow() throws {
        let script = try makeScript("125,1,10\n200,1,20\n300,1,0\n")
        let first = script.rows[0].time
        XCTAssertNil(ScriptCursor.index(at: 0, in: script))
        XCTAssertNil(ScriptCursor.index(at: -1, in: script))
        XCTAssertNil(ScriptCursor.index(at: first.nextDown, in: script))
        XCTAssertEqual(ScriptCursor.index(at: first, in: script), 0)
        XCTAssertEqual(ScriptCursor.index(at: first.nextUp, in: script), 0)
    }

    // 行の切り替わりの手前・ちょうど・先。
    func testBoundaryBetweenRows() throws {
        let script = try makeScript("125,1,10\n200,1,20\n300,1,0\n")
        let second = script.rows[1].time
        XCTAssertEqual(ScriptCursor.index(at: 15, in: script), 0)
        XCTAssertEqual(ScriptCursor.index(at: second.nextDown, in: script), 0)
        XCTAssertEqual(ScriptCursor.index(at: second, in: script), 1)
        XCTAssertEqual(ScriptCursor.index(at: second.nextUp, in: script), 1)
    }

    // 最後の行より後は最後の行。
    func testAfterLastRow() throws {
        let script = try makeScript("125,1,10\n200,1,20\n300,1,0\n")
        XCTAssertEqual(ScriptCursor.index(at: script.rows[2].time, in: script), 2)
        XCTAssertEqual(ScriptCursor.index(at: 1_000_000, in: script), 2)
    }

    // 同じ時刻が続く時、有効なのは後の行。
    func testDuplicateTimesResolveToLaterRow() throws {
        let script = try makeScript("0,1,1\n100,1,10\n100,1,20\n100,1,30\n200,1,0\n")
        let found = try XCTUnwrap(ScriptCursor.index(at: 10, in: script))
        XCTAssertEqual(script.rows[found].commands, [rotate(30, true)])
        let later = try XCTUnwrap(ScriptCursor.index(at: 15, in: script))
        XCTAssertEqual(script.rows[later].commands, [rotate(30, true)])
    }

    // 行が 1 つ。
    func testSingleRow() throws {
        let script = try makeScript("125,1,10\n")
        let time = script.rows[0].time
        XCTAssertNil(ScriptCursor.index(at: time.nextDown, in: script))
        XCTAssertEqual(ScriptCursor.index(at: time, in: script), 0)
        XCTAssertEqual(ScriptCursor.index(at: time + 100, in: script), 0)
    }

    // 多い行でも全ての区切りで正しい（二分探索の端）。
    func testEveryBoundaryOfManyRows() throws {
        let text = (1...101).map { "\($0 * 10),1,\($0 % 100)" }.joined(separator: "\n")
        let script = try makeScript(text)
        XCTAssertEqual(script.rows.count, 101)
        for (i, row) in script.rows.enumerated() {
            XCTAssertEqual(ScriptCursor.index(at: row.time, in: script), i)
            XCTAssertEqual(ScriptCursor.index(at: row.time.nextDown, in: script), i == 0 ? nil : i - 1)
        }
    }
}

final class ChannelMapperTests: XCTestCase {
    // idle が使われたことが分かる値にする。
    private let idle = ActuatorCommand.rotate(speed: 7, clockwise: true)
    private let left = ActuatorCommand.rotate(speed: 10, clockwise: true)
    private let right = ActuatorCommand.rotate(speed: 20, clockwise: false)
    private let third = ActuatorCommand.rotate(speed: 30, clockwise: true)

    private func map(_ commands: [ActuatorCommand]?, _ channels: Int, swap: Bool = false) -> [ActuatorCommand] {
        ChannelMapper.map(commands, deviceChannels: channels, swap: swap, idle: idle)
    }

    // 規則1: nil は全部 idle。
    func testNilCommandsGiveIdle() {
        XCTAssertEqual(map(nil, 1), [idle])
        XCTAssertEqual(map(nil, 2), [idle, idle])
        XCTAssertEqual(map(nil, 2, swap: true), [idle, idle])
    }

    // 規則2: 台本 1ch は全チャンネル同じ。swap は効かない。
    func testSingleScriptChannelIsCopied() {
        for swap in [false, true] {
            XCTAssertEqual(map([left], 1, swap: swap), [left])
            XCTAssertEqual(map([left], 2, swap: swap), [left, left])
            XCTAssertEqual(map([left], 3, swap: swap), [left, left, left])
        }
    }

    // 規則3: 2ch から 2ch。swap で左右を入れ替える。
    func testTwoToTwo() {
        XCTAssertEqual(map([left, right], 2), [left, right])
        XCTAssertEqual(map([left, right], 2, swap: true), [right, left])
    }

    // 規則4: 2ch から 1ch は左、swap なら右。
    func testTwoToOne() {
        XCTAssertEqual(map([left, right], 1), [left])
        XCTAssertEqual(map([left, right], 1, swap: true), [right])
    }

    // 規則5: 足りない分は idle。
    func testOtherCombinationsPadWithIdle() {
        XCTAssertEqual(map([left, right], 3), [left, right, idle])
        XCTAssertEqual(map([], 2), [idle, idle])
    }

    // 規則5: 多い分は先頭から取る。
    func testOtherCombinationsTakeFromStart() {
        XCTAssertEqual(map([left, right, third], 2), [left, right])
        XCTAssertEqual(map([left, right, third], 1), [left])
        XCTAssertEqual(map([left, right, third], 3), [left, right, third])
    }
}

final class SyncClockTests: XCTestCase {
    // playerTime - outputLatency + userOffset。
    func testScriptTimeFormula() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 10, outputLatency: 0.25, userOffset: 0.5), 10.25, accuracy: 1e-9)
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 10, outputLatency: 0.25, userOffset: -0.5), 9.25, accuracy: 1e-9)
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 12.5, outputLatency: 0, userOffset: 0), 12.5, accuracy: 1e-9)
    }

    // 0 で切り上げない（負になりうる）。
    func testScriptTimeCanBeNegative() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 0, outputLatency: 0.2, userOffset: 0), -0.2, accuracy: 1e-9)
    }

    // loopDuration が nil なら負のまま。
    func testNegativeTimeStaysWithoutLoop() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 0.25, outputLatency: 0.5, userOffset: 0, loopDuration: nil),
                       -0.25, accuracy: 1e-9)
    }

    // 負で loopDuration があれば足す（遅延でも userOffset でも）。
    func testNegativeTimeWrapsWithLoop() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 0.25, outputLatency: 0.5, userOffset: 0, loopDuration: 180),
                       179.75, accuracy: 1e-9)
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 1, outputLatency: 0, userOffset: -2, loopDuration: 10),
                       9, accuracy: 1e-9)
    }

    // 足しても負なら負のまま（1 回だけ足す）。
    func testStillNegativeAfterAddingLoop() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 0, outputLatency: 5, userOffset: 0, loopDuration: 3),
                       -2, accuracy: 1e-9)
    }

    // 0 と正の時は loopDuration があっても足さない。
    func testNonNegativeTimeIgnoresLoop() {
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 0.5, outputLatency: 0.5, userOffset: 0, loopDuration: 180),
                       0, accuracy: 1e-9)
        XCTAssertEqual(SyncClock.scriptTime(playerTime: 10, outputLatency: 0, userOffset: 0, loopDuration: 3),
                       10, accuracy: 1e-9)
    }
}
