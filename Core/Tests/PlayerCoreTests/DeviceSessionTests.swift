import Foundation
import PlayerCore
import XCTest

// 試作の仕様 §2（DeviceSession と PlaybackSnapshot）。部品の規則は核の仕様 §5〜§8。
final class DeviceSessionTests: XCTestCase {
    private let cycloneID = "vorze-cyclone-sa"   // 1ch
    private let twID = "vorze-ufo-tw"            // 2ch

    // 仕様 §6 の式から計算した byte。回転の 1 byte は (時計回りなら 0x80) | 速さ、速さ 0 は 0x80。
    private let cycStop: [UInt8] = [0x01, 0x01, 0x80]
    private let cycCW20: [UInt8] = [0x01, 0x01, 0x94]
    private let cycCCW40: [UInt8] = [0x01, 0x01, 0x28]
    private let cycCW60: [UInt8] = [0x01, 0x01, 0xBC]
    private let cycCCW10: [UInt8] = [0x01, 0x01, 0x0A]
    private let cycCCW30: [UInt8] = [0x01, 0x01, 0x1E]
    private let twStop: [UInt8] = [0x05, 0x80, 0x80]

    // MARK: - 道具

    private func profile(_ id: String) throws -> DeviceProfile {
        try XCTUnwrap(DeviceCatalog.bundled().profile(id: id))
    }

    private func script(_ text: String) throws -> Script {
        try ScriptParser.parse(csv(text), formatID: nil).script
    }

    // 1ch の台本。行の時刻は 1, 2, 3, 4, 5 秒。全ての回転行の byte が互いに違う。
    private func monoScript() throws -> Script {
        try script("10,1,20\n20,0,40\n30,1,60\n40,0,10\n50,1,0\n")
    }

    // 2ch の台本。行の時刻は 1, 2, 3 秒。
    private func dualScript() throws -> Script {
        try script("10,1,20,0,30\n20,0,40,1,50\n30,1,0,1,0\n")
    }

    private func makeSession(_ id: String, script: Script?) throws -> DeviceSession {
        var session = try DeviceSession(profile: try profile(id))
        session.script = script
        return session
    }

    private func snapshot(_ playerTime: Double, playing: Bool = true, latency: Double = 0,
                          offset: Double = 0, loop: Double? = nil) -> PlaybackSnapshot {
        PlaybackSnapshot(playerTime: playerTime, isPlaying: playing, outputLatency: latency,
                         userOffset: offset, loopDuration: loop)
    }

    private func idle(_ id: String) throws -> [ActuatorCommand] {
        let target = try profile(id)
        let encoder = try EncoderRegistry.standard.encoder(for: target)
        return Array(repeating: encoder.idleCommand, count: target.channelCount)
    }

    // 1 回 step して、write が出たらその場で完了させる。出た動作を順に返す（完了から出た分も含む）。
    private func drive(_ session: inout DeviceSession, _ state: PlaybackSnapshot, now: Double) throws -> [GateAction] {
        var actions: [GateAction] = []
        var action = try session.step(state, now: now)
        while action != GateAction.none && actions.count < 5 {
            actions.append(action)
            if case .write = action {
                action = session.writeCompleted(now: now)
            } else {
                break
            }
        }
        return actions
    }

    // MARK: - desiredCommands: idle になる条件

    // 再生していなければ、台本の行の上でも全チャンネル idle。
    func testDesiredIsIdleWhenNotPlaying() throws {
        let mono = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(mono.desiredCommands(snapshot(1.5, playing: false)), try idle(cycloneID))
        let dual = try makeSession(twID, script: try dualScript())
        XCTAssertEqual(dual.desiredCommands(snapshot(1.5, playing: false)), try idle(twID))
    }

    // 台本がなければ全チャンネル idle。
    func testDesiredIsIdleWithoutScript() throws {
        for id in [cycloneID, twID] {
            let session = try makeSession(id, script: nil)
            XCTAssertEqual(session.desiredCommands(snapshot(1.5)), try idle(id), id)
        }
    }

    // 最初の行より前は全チャンネル idle。
    func testDesiredIsIdleBeforeFirstRow() throws {
        let script = try dualScript()
        let session = try makeSession(twID, script: script)
        for time in [0, 0.5, script.rows[0].time.nextDown] {
            XCTAssertEqual(session.desiredCommands(snapshot(time)), try idle(twID), "\(time)")
        }
    }

    // MARK: - desiredCommands: 行の選び方

    // 行の時刻ちょうど・1つ手前・行の間・最後の行より後。
    func testDesiredFollowsRows() throws {
        let script = try monoScript()
        let session = try makeSession(cycloneID, script: script)
        let second = script.rows[1].time
        XCTAssertEqual(session.desiredCommands(snapshot(script.rows[0].time)), [rotate(20, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(20, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(second.nextDown)), [rotate(20, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(second)), [rotate(40, false)])
        XCTAssertEqual(session.desiredCommands(snapshot(2.5)), [rotate(40, false)])
        XCTAssertEqual(session.desiredCommands(snapshot(4.5)), [rotate(10, false)])
        XCTAssertEqual(session.desiredCommands(snapshot(1000)), script.rows[4].commands)
    }

    // MARK: - desiredCommands: チャンネル

    // 1ch の台本を 2ch の機器に使うと左右同じ。swap は効かない。
    func testMonoScriptOnDualDevice() throws {
        var session = try makeSession(twID, script: try monoScript())
        for swap in [false, true] {
            session.swap = swap
            XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(20, true), rotate(20, true)], "\(swap)")
        }
    }

    // 2ch の台本を 1ch の機器に使うと左。swap なら右。
    func testDualScriptOnMonoDevice() throws {
        var session = try makeSession(cycloneID, script: try dualScript())
        XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(20, true)])
        session.swap = true
        XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(30, false)])
    }

    // 2ch の台本を 2ch の機器に使う。swap で左右が入れ替わる。
    func testDualScriptOnDualDevice() throws {
        var session = try makeSession(twID, script: try dualScript())
        XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(20, true), rotate(30, false)])
        session.swap = true
        XCTAssertEqual(session.desiredCommands(snapshot(1.5)), [rotate(30, false), rotate(20, true)])
    }

    // swap は step が書く byte にも効く。
    func testSwapChangesWrittenBytes() throws {
        var session = try makeSession(twID, script: try dualScript())
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0), [GateAction.write([0x05, 0x94, 0x1E])])
        session.swap = true
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0.02), [GateAction.write([0x05, 0x1E, 0x94])])
    }

    // MARK: - desiredCommands: 時刻の補正

    // 出力の遅れ 0.2 秒なら、0.2 秒前の行になる。
    func testOutputLatencyDelaysRows() throws {
        let session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(session.desiredCommands(snapshot(2.1)), [rotate(40, false)])
        XCTAssertEqual(session.desiredCommands(snapshot(2.1, latency: 0.2)), [rotate(20, true)])
    }

    // userOffset は正なら先の行、負なら前の行。遅れと打ち消し合う。
    func testUserOffsetShiftsRows() throws {
        let session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(session.desiredCommands(snapshot(1.9, offset: 0.2)), [rotate(40, false)])
        XCTAssertEqual(session.desiredCommands(snapshot(2.1, offset: -0.2)), [rotate(20, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(2.1, latency: 0.2, offset: 0.2)), [rotate(40, false)])
    }

    // 1曲ループの曲の頭の直後は、前の周の末尾の行。loopDuration がなければ idle。
    func testLoopHeadUsesTailOfPreviousLap() throws {
        let session = try makeSession(cycloneID, script: try script("10,1,20\n20,0,40\n30,1,60\n"))
        XCTAssertEqual(session.desiredCommands(snapshot(0.1, latency: 0.2, loop: 10)), [rotate(60, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(0.1, offset: -0.2, loop: 10)), [rotate(60, true)])
        XCTAssertEqual(session.desiredCommands(snapshot(0.1, latency: 0.2)), try idle(cycloneID))
    }

    // MARK: - manualOverride

    // manualOverride は、台本がなくても、再生していなくても優先する。
    func testManualOverrideWinsOverScriptAndPlaying() throws {
        let manual = [rotate(30, false)]
        let scripts: [Script?] = [nil, try monoScript()]
        for script in scripts {
            var session = try makeSession(cycloneID, script: script)
            session.manualOverride = manual
            for playing in [false, true] {
                XCTAssertEqual(session.desiredCommands(snapshot(1.5, playing: playing)), manual, "\(playing)")
            }
            XCTAssertEqual(try drive(&session, snapshot(1.5, playing: false), now: 0), [GateAction.write(cycCCW30)])
        }
    }

    // manualOverride を nil に戻すと、次の step で台本の状態（停止中なら idle）に戻る。
    func testClearingManualOverrideRestoresState() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        session.manualOverride = [rotate(30, false)]
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0), [GateAction.write(cycCCW30)])
        session.manualOverride = nil
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0.02), [GateAction.write(cycCW20)])
        session.manualOverride = [rotate(30, false)]
        XCTAssertEqual(try drive(&session, snapshot(1.5, playing: false), now: 0.04), [GateAction.write(cycCCW30)])
        session.manualOverride = nil
        XCTAssertEqual(try drive(&session, snapshot(1.5, playing: false), now: 0.06), [GateAction.write(cycStop)])
    }

    // manualOverride の数が channelCount と違えば CHANNEL_MISMATCH。
    func testManualOverrideChannelMismatch() throws {
        for (id, expected, found) in [(cycloneID, 1, 0), (cycloneID, 1, 2), (twID, 2, 1), (twID, 2, 3)] {
            var session = try makeSession(id, script: nil)
            session.manualOverride = Array(repeating: rotate(30, true), count: found)
            XCTAssertThrowsError(try session.step(snapshot(0, playing: false), now: 0), "\(id) \(found)") { error in
                XCTAssertEqual(error as? DeviceError, .channelMismatch(expected: expected, found: found))
                XCTAssertEqual((error as? DeviceError)?.code, "CHANNEL_MISMATCH")
            }
        }
    }

    // MARK: - step

    // 渡した profile を持つ。最初は isSettled でない。
    func testInitialState() throws {
        let session = try makeSession(twID, script: nil)
        XCTAssertEqual(session.profile.id, twID)
        XCTAssertEqual(session.profile.channelCount, 2)
        XCTAssertFalse(session.isSettled)
    }

    // 最初の step は idle でも必ず write。
    func testFirstStepWritesEvenWhenIdle() throws {
        for (id, stop) in [(cycloneID, cycStop), (twID, twStop)] {
            var session = try makeSession(id, script: nil)
            XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 0), GateAction.write(stop), id)
        }
    }

    // 最初の行より前の step は停止を書く。
    func testStepBeforeFirstRowWritesStop() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(0.5), now: 0), GateAction.write(cycStop))
    }

    // 完了後に同じ状態なら none、状態が変われば write。
    func testStepWritesOnlyOnChange() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        XCTAssertFalse(session.isSettled)
        XCTAssertEqual(session.writeCompleted(now: 0.01), GateAction.none)
        XCTAssertTrue(session.isSettled)
        XCTAssertEqual(try session.step(snapshot(1.52), now: 0.02), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(1.54), now: 0.04), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(2.5), now: 0.06), GateAction.write(cycCCW40))
    }

    // 台本を外すと、次の step で停止が出る。
    func testRemovingScriptStops() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0), [GateAction.write(cycCW20)])
        session.script = nil
        XCTAssertEqual(try drive(&session, snapshot(1.52), now: 0.02), [GateAction.write(cycStop)])
    }

    // 書込み中に状態が何度も変わっても、完了時に出るのは最後の1つ。
    func testOnlyLatestStateIsWrittenAfterCompletion() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        XCTAssertEqual(try session.step(snapshot(2.5), now: 0.02), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(3.5), now: 0.04), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(4.5), now: 0.06), GateAction.none)
        XCTAssertEqual(session.writeCompleted(now: 0.08), GateAction.write(cycCCW10))
        XCTAssertEqual(session.writeCompleted(now: 0.1), GateAction.none)
        XCTAssertTrue(session.isSettled)
    }

    // keepalive は profile の 5 秒。4.99 は none、5.0 ちょうどで今の状態を送り直す。
    func testKeepaliveResendsCurrentState() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0), [GateAction.write(cycCW20)])
        XCTAssertEqual(try session.step(snapshot(1.5), now: 4.99), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(1.5), now: 5.0), GateAction.write(cycCW20))
    }

    // keepalive の秒数は profile の値を使う（同梱の 5 秒の決め打ちではない）。
    func testKeepaliveComesFromProfile() throws {
        let json = """
        {"id":"test-device","displayName":"Test","advertisedNames":["TEST"],
         "serviceUUID":"00000000-0000-0000-0000-000000000001",
         "writeCharacteristicUUID":"00000000-0000-0000-0000-000000000002",
         "channelCount":1,"encoder":"vorze.rotate.single","params":{"deviceByte":9},
         "keepaliveSeconds":1.5,"writeWithResponse":true}
        """
        var session = try DeviceSession(profile: try JSONDecoder().decode(DeviceProfile.self, from: Data(json.utf8)))
        let stop: [UInt8] = [0x09, 0x01, 0x80]
        XCTAssertEqual(try drive(&session, snapshot(0, playing: false), now: 0), [GateAction.write(stop)])
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 1.49), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 1.5), GateAction.write(stop))
    }

    // submit が write を返した周回は tick の結果を足さない（打ち切り 0 秒で見分ける）。
    func testStepReturnsAtMostOneAction() throws {
        var session = try DeviceSession(profile: try profile(cycloneID), writeTimeoutSeconds: 0)
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 0), GateAction.write(cycStop))
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 0), GateAction.stalled)
    }

    // MARK: - 止まる（要件の核心）

    // 回転中に音が止まると停止が出る。その書込みが失敗したらすぐ停止を送り直し、完了で isSettled。
    func testPauseStopsAndFailedStopIsResent() throws {
        let cases: [(String, Script, [UInt8], [UInt8])] = [
            (cycloneID, try monoScript(), cycCW20, cycStop),
            (twID, try dualScript(), [0x05, 0x94, 0x1E], twStop),
        ]
        for (id, script, moving, stop) in cases {
            var session = try makeSession(id, script: script)
            XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(moving), id)
            XCTAssertEqual(session.writeCompleted(now: 0.01), GateAction.none, id)
            XCTAssertEqual(try session.step(snapshot(1.5, playing: false), now: 0.02), GateAction.write(stop), id)
            XCTAssertFalse(session.isSettled, id)
            XCTAssertEqual(session.writeFailed(now: 0.03), GateAction.write(stop), id)
            XCTAssertFalse(session.isSettled, id)
            XCTAssertEqual(try session.step(snapshot(1.5, playing: false), now: 0.04), GateAction.none, id)
            XCTAssertEqual(session.writeCompleted(now: 0.05), GateAction.none, id)
            XCTAssertTrue(session.isSettled, id)
        }
    }

    // 回転の書込み中に止まっても、完了した所で停止が出る。
    func testPauseWhileMoveIsInFlightStopsOnCompletion() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        XCTAssertEqual(try session.step(snapshot(1.5, playing: false), now: 0.02), GateAction.none)
        XCTAssertEqual(session.writeCompleted(now: 0.04), GateAction.write(cycStop))
        XCTAssertEqual(session.writeCompleted(now: 0.06), GateAction.none)
        XCTAssertTrue(session.isSettled)
    }

    // 一時停止のまま 20ms ごとに 10 秒回しても、出るのは停止だけ（最初の停止と keepalive）。
    func testPausedForTenSecondsWritesOnlyStop() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0.1), [GateAction.write(cycCW20)])
        var actions: [GateAction] = []
        for i in 1...500 {
            actions += try drive(&session, snapshot(1.5, playing: false), now: 0.1 + Double(i) * 0.02)
        }
        XCTAssertEqual(actions, [GateAction.write(cycStop), GateAction.write(cycStop)])
        XCTAssertTrue(session.isSettled)
    }

    // MARK: - 打ち切りと失敗

    // 書込み中は 1.99 秒まで none、2.0 秒ちょうどで stalled。
    func testWriteTimeoutBoundary() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        XCTAssertEqual(try session.step(snapshot(1.5), now: 1.99), GateAction.none)
        XCTAssertEqual(try session.step(snapshot(1.5), now: 2.0), GateAction.stalled)
    }

    // 書込み中のまま step し続けると stalled は1回だけ。reset 後の最初の step は同じ状態でも write。
    func testStalledOnceThenResetRewrites() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        var actions: [GateAction] = []
        for i in 1...200 {                              // 20ms 周期で 4 秒
            let action = try session.step(snapshot(1.5), now: Double(i) / 50)
            if action != GateAction.none { actions.append(action) }
        }
        XCTAssertEqual(actions, [GateAction.stalled])
        session.reset()
        XCTAssertFalse(session.isSettled)
        XCTAssertEqual(try session.step(snapshot(1.5), now: 4.02), GateAction.write(cycCW20))
    }

    // 送り終えた後でも、reset の後の最初の step は write。
    func testResetForgetsDeliveredState() throws {
        var session = try makeSession(cycloneID, script: nil)
        XCTAssertEqual(try drive(&session, snapshot(0, playing: false), now: 0), [GateAction.write(cycStop)])
        session.reset()
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 0.02), GateAction.write(cycStop))
    }

    // 連続の失敗 3 回で stalled。以後は none。
    func testThreeConsecutiveFailuresStall() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try session.step(snapshot(1.5), now: 0), GateAction.write(cycCW20))
        XCTAssertEqual(session.writeFailed(now: 0.01), GateAction.write(cycCW20))
        XCTAssertEqual(session.writeFailed(now: 0.02), GateAction.write(cycCW20))
        XCTAssertEqual(session.writeFailed(now: 0.03), GateAction.stalled)
        XCTAssertEqual(try session.step(snapshot(2.5), now: 0.04), GateAction.none)
        XCTAssertFalse(session.isSettled)
    }

    // init の maxConsecutiveFailures が門に渡る。
    func testMaxConsecutiveFailuresArgument() throws {
        var session = try DeviceSession(profile: try profile(cycloneID), maxConsecutiveFailures: 1)
        XCTAssertEqual(try session.step(snapshot(0, playing: false), now: 0), GateAction.write(cycStop))
        XCTAssertEqual(session.writeFailed(now: 0.01), GateAction.stalled)
    }

    // MARK: - seek

    // 後ろへ・前へ飛ぶと、次の step で飛んだ先の行だけが出る（途中の行は送らない）。
    func testSeekJumpsDirectlyToTargetRow() throws {
        var session = try makeSession(cycloneID, script: try monoScript())
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0), [GateAction.write(cycCW20)])
        XCTAssertEqual(try drive(&session, snapshot(4.5), now: 0.02), [GateAction.write(cycCCW10)])
        XCTAssertEqual(try drive(&session, snapshot(1.5), now: 0.04), [GateAction.write(cycCW20)])
        XCTAssertEqual(try drive(&session, snapshot(3.5), now: 0.06), [GateAction.write(cycCW60)])
        XCTAssertEqual(try drive(&session, snapshot(0.5), now: 0.08), [GateAction.write(cycStop)])
    }

    // MARK: - init

    // 未知の encoder の profile は UNKNOWN_ENCODER。
    func testInitRejectsUnknownEncoder() throws {
        let json = """
        {"id":"test-device","displayName":"Test","advertisedNames":["TEST"],
         "serviceUUID":"00000000-0000-0000-0000-000000000001",
         "writeCharacteristicUUID":"00000000-0000-0000-0000-000000000002",
         "channelCount":1,"encoder":"none.such","params":{"deviceByte":9},
         "keepaliveSeconds":5,"writeWithResponse":true}
        """
        let profile = try JSONDecoder().decode(DeviceProfile.self, from: Data(json.utf8))
        XCTAssertThrowsError(try DeviceSession(profile: profile)) { error in
            XCTAssertEqual(error as? DeviceError, .unknownEncoder("none.such"))
            XCTAssertEqual((error as? DeviceError)?.code, "UNKNOWN_ENCODER")
        }
    }
}
