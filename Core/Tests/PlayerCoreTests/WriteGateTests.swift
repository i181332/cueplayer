import PlayerCore
import XCTest

// 仕様 §7（書込みの門）と §8（呼ぶ側の約束）。
// 「ちょうど」の境界は、2進で正確な時刻（整数、0.5、1.5 など）で作る。
final class WriteGateTests: XCTestCase {
    private let a: [UInt8] = [0x01, 0x01, 0xB2]     // 時計回り 50
    private let b: [UInt8] = [0x01, 0x01, 0x32]     // 反時計回り 50
    private let c: [UInt8] = [0x01, 0x01, 0x80]     // 停止（idle）

    private func makeGate(keepalive: Double = 5.0, timeout: Double = 2.0, failures: Int = 3) -> WriteGate {
        WriteGate(keepaliveSeconds: keepalive, writeTimeoutSeconds: timeout, maxConsecutiveFailures: failures)
    }

    // a を時刻 0 に送り終えた状態。
    private func sentGate() -> WriteGate {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.writeCompleted(now: 0)
        return gate
    }

    // stalled の後は、何を呼んでも none で、isSettled は false。
    private func assertDead(_ gate: inout WriteGate, now: Double,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(gate.submit(a, now: now), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.submit(b, now: now), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.submit(c, now: now), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.tick(now: now + 100), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.writeCompleted(now: now + 101), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.submit(b, now: now + 102), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.writeFailed(now: now + 103), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.submit(c, now: now + 104), GateAction.none, file: file, line: line)
        XCTAssertEqual(gate.tick(now: now + 200), GateAction.none, file: file, line: line)
        XCTAssertFalse(gate.isSettled, file: file, line: line)
    }

    // MARK: - 既定値

    // 既定値は keepalive 5 秒、打ち切り 2 秒、失敗 3 回。
    func testDefaultValues() {
        XCTAssertEqual(WriteGate.defaultKeepaliveSeconds, 5.0)
        XCTAssertEqual(WriteGate.defaultWriteTimeoutSeconds, 2.0)
        XCTAssertEqual(WriteGate.defaultMaxConsecutiveFailures, 3)
    }

    // MARK: - submit と writeCompleted

    // 最初の submit は write。
    func testFirstSubmitWrites() {
        var gate = makeGate()
        XCTAssertEqual(gate.submit(a, now: 0), GateAction.write(a))
    }

    // 送り終えた後、同じ値は none。違う値は write。
    func testSameAsDeliveredIsNone() {
        var gate = sentGate()
        XCTAssertEqual(gate.submit(a, now: 1), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 1), GateAction.write(b))
    }

    // 書込み中の submit は none。
    func testSubmitWhileWritingIsNone() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.submit(b, now: 0.1), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 0.2), GateAction.none)
    }

    // 書込み中に何度も submit すると、完了時に最新の望みだけ出る。
    func testOnlyLatestDesiredIsWritten() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        _ = gate.submit(a, now: 0.2)
        _ = gate.submit(c, now: 0.3)
        XCTAssertEqual(gate.writeCompleted(now: 0.4), GateAction.write(c))
        XCTAssertEqual(gate.writeCompleted(now: 0.5), GateAction.none)
        XCTAssertEqual(gate.submit(c, now: 0.6), GateAction.none)
    }

    // 最新の望みが今送り終えた物と同じなら none。
    func testDesiredEqualToDeliveredIsNone() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        _ = gate.submit(a, now: 0.2)
        XCTAssertEqual(gate.writeCompleted(now: 0.3), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 0.4), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 0.5), GateAction.write(b))
    }

    // MARK: - writeFailed

    // 完了の前に失敗したら、同じ値をすぐ送り直す（送れた扱いにしない）。
    func testFailureResendsSameValueImmediately() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeFailed(now: 0.1), GateAction.write(a))
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.submit(a, now: 0.2), GateAction.none)     // 送り直しが書込み中
        XCTAssertEqual(gate.writeCompleted(now: 0.3), GateAction.none)
        XCTAssertTrue(gate.isSettled)
    }

    // 失敗の時に望みが変わっていれば、新しい望みを出す。
    func testFailureSendsNewestDesired() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        XCTAssertEqual(gate.writeFailed(now: 0.2), GateAction.write(b))
        XCTAssertEqual(gate.writeCompleted(now: 0.3), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 0.4), GateAction.none)
    }

    // 失敗は「最後に送り終えた物」を忘れる。前に送り終えた値に戻っていても送り直す。
    func testFailureForgetsDelivered() {
        var gate = sentGate()
        XCTAssertEqual(gate.submit(b, now: 1), GateAction.write(b))
        XCTAssertEqual(gate.submit(a, now: 1.1), GateAction.none)
        XCTAssertEqual(gate.writeFailed(now: 1.2), GateAction.write(a))
    }

    // 連続の失敗が max に達したら stalled を 1 回だけ。以後は reset まで none。
    func testConsecutiveFailuresStallOnce() {
        var gate = makeGate(failures: 3)
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeFailed(now: 0.1), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 0.2), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 0.3), GateAction.stalled)
        XCTAssertEqual(gate.writeFailed(now: 0.4), GateAction.none)
        assertDead(&gate, now: 1)
    }

    // max が 1 なら最初の失敗で stalled。
    func testSingleFailureStallsWhenMaxIsOne() {
        var gate = makeGate(failures: 1)
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeFailed(now: 0.1), GateAction.stalled)
        assertDead(&gate, now: 1)
    }

    // 途中で成功すると失敗の数は 0 に戻る。
    func testSuccessResetsFailureCount() {
        var gate = makeGate(failures: 3)
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeFailed(now: 0.1), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 0.2), GateAction.write(a))
        XCTAssertEqual(gate.writeCompleted(now: 0.3), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 0.4), GateAction.write(b))
        XCTAssertEqual(gate.writeFailed(now: 0.5), GateAction.write(b))
        XCTAssertEqual(gate.writeFailed(now: 0.6), GateAction.write(b))
        XCTAssertEqual(gate.writeFailed(now: 0.7), GateAction.stalled)
    }

    // stalled の後でも reset すれば使え、失敗の数も 0 から。
    func testResetAfterFailureStall() {
        var gate = makeGate(failures: 2)
        _ = gate.submit(a, now: 0)
        _ = gate.writeFailed(now: 0.1)
        XCTAssertEqual(gate.writeFailed(now: 0.2), GateAction.stalled)
        gate.reset()
        XCTAssertEqual(gate.submit(a, now: 1), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 1.1), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 1.2), GateAction.stalled)
    }

    // MARK: - 書込み中でない時の通知

    // 何も始めていない時の通知は none で、何も変えない。
    func testNotificationsBeforeAnySubmitAreIgnored() {
        var gate = makeGate(failures: 1)
        XCTAssertEqual(gate.writeCompleted(now: 0), GateAction.none)
        XCTAssertEqual(gate.writeFailed(now: 0.1), GateAction.none)
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 101), GateAction.write(a))
    }

    // 送り終えた後の余分な通知は、送り終えた物も失敗の数も変えない。
    func testNotificationsWhileIdleAreIgnored() {
        var gate = sentGate()
        for now in [1.0, 2.0, 3.0] {
            XCTAssertEqual(gate.writeFailed(now: now), GateAction.none)
        }
        XCTAssertEqual(gate.writeCompleted(now: 3.5), GateAction.none)
        XCTAssertTrue(gate.isSettled)
        XCTAssertEqual(gate.submit(a, now: 4), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 4), GateAction.write(b))
        XCTAssertEqual(gate.writeFailed(now: 4.1), GateAction.write(b))   // 1 回目の失敗
    }

    // reset の後に遅れて届いた通知は無視する。
    func testLateNotificationsAfterResetAreIgnored() {
        for failed in [false, true] {
            var gate = makeGate(failures: 1)
            _ = gate.submit(a, now: 0)
            gate.reset()
            let late = failed ? gate.writeFailed(now: 0.1) : gate.writeCompleted(now: 0.1)
            XCTAssertEqual(late, GateAction.none, "failed \(failed)")
            XCTAssertFalse(gate.isSettled, "failed \(failed)")
            XCTAssertEqual(gate.submit(a, now: 0.2), GateAction.write(a), "failed \(failed)")
        }
    }

    // MARK: - 打ち切り

    // 1.99 は none、ちょうど 2.0 で stalled、次の tick は none。
    func testTimeoutBoundary() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.tick(now: 1.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.stalled)
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // 打ち切りの stalled の後も、すべて none。
    func testEverythingIsNoneAfterTimeoutStall() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.5)
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.stalled)
        assertDead(&gate, now: 3)
    }

    // stalled の後に完了が届いても、書込み中のまま（何も出ない）。
    func testLateCompletionAfterStallDoesNotRelease() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.5)
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.stalled)
        XCTAssertEqual(gate.writeCompleted(now: 2.5), GateAction.none)
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.submit(c, now: 3), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 3), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // 完了から出た write の打ち切りは、その write を返した時刻から数える。
    func testTimeoutCountsFromFollowUpWrite() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.5)
        XCTAssertEqual(gate.writeCompleted(now: 1.5), GateAction.write(b))
        XCTAssertEqual(gate.tick(now: 3.49), GateAction.none)
        XCTAssertEqual(gate.tick(now: 3.5), GateAction.stalled)
        XCTAssertEqual(gate.tick(now: 3.5), GateAction.none)
    }

    // 失敗の送り直しの打ち切りは、送り直しを返した時刻から数える。
    func testTimeoutCountsFromResend() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeFailed(now: 1.5), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.none)
        XCTAssertEqual(gate.tick(now: 3.49), GateAction.none)
        XCTAssertEqual(gate.tick(now: 3.5), GateAction.stalled)
    }

    // 打ち切りは submit の時刻ではなく write を返した時刻から（書込み中の submit で延びない）。
    func testSubmitWhileWritingDoesNotExtendTimeout() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 1.5)
        XCTAssertEqual(gate.tick(now: 2.0), GateAction.stalled)
    }

    // keepalive の write も打ち切りの対象。
    func testKeepaliveWriteCanStall() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 6.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 7.0), GateAction.stalled)
    }

    // MARK: - keepalive

    // 4.99 は none、ちょうど 5.0 で write。
    func testKeepaliveBoundary() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 4.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
    }

    // keepalive は完了の時刻ではなく write を返した時刻から数える。
    func testKeepaliveCountsFromWriteNotCompletion() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeCompleted(now: 1.5), GateAction.none)
        XCTAssertEqual(gate.tick(now: 4.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
    }

    // 次の keepalive は、前の keepalive の write から数える。
    func testKeepaliveRepeats() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.writeCompleted(now: 6.5), GateAction.none)
        XCTAssertEqual(gate.tick(now: 9.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 10.0), GateAction.write(a))
    }

    // keepalive で送るのは最新の望み（古い値は送らない）。
    func testKeepaliveSendsLatestDesired() {
        var gate = sentGate()
        XCTAssertEqual(gate.submit(b, now: 1), GateAction.write(b))
        XCTAssertEqual(gate.writeCompleted(now: 1), GateAction.none)
        XCTAssertEqual(gate.tick(now: 5.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 6.0), GateAction.write(b))
    }

    // 一度も submit していなければ keepalive は出ない。
    func testNoKeepaliveBeforeAnySubmit() {
        var gate = makeGate()
        XCTAssertEqual(gate.tick(now: 0), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // 書込み中は keepalive の時間が過ぎても出さない。
    func testNoKeepaliveWhileWriting() {
        var gate = makeGate(keepalive: 5, timeout: 10)
        _ = gate.submit(a, now: 0)
        _ = gate.writeCompleted(now: 0)
        XCTAssertEqual(gate.submit(b, now: 1), GateAction.write(b))
        XCTAssertEqual(gate.tick(now: 7), GateAction.none)
    }

    // keepalive の write の失敗も、すぐ送り直す。
    func testFailedKeepaliveIsResent() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.writeFailed(now: 5.5), GateAction.write(a))
        XCTAssertFalse(gate.isSettled)
    }

    // MARK: - reset

    // reset の後は同じ値でも write。keepalive も出ない。
    func testResetForgetsDelivered() {
        var gate = sentGate()
        gate.reset()
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 101), GateAction.write(a))
    }

    // reset は書込み中と最新の望みも忘れる。
    func testResetForgetsDesired() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        gate.reset()
        XCTAssertEqual(gate.writeCompleted(now: 0.2), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.submit(b, now: 101), GateAction.write(b))
    }

    // 打ち切りの stalled は reset で解け、打ち切りは新しい write から数える。
    func testResetAfterTimeoutStall() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.tick(now: 3), GateAction.stalled)
        gate.reset()
        XCTAssertEqual(gate.submit(a, now: 4), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 5.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 6.0), GateAction.stalled)
    }

    // MARK: - isSettled

    // 初期は false。write の直後は false、完了後に true。
    func testIsSettledAfterCompletionOnly() {
        var gate = makeGate()
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.submit(a, now: 0), GateAction.write(a))
        XCTAssertFalse(gate.isSettled)
        _ = gate.writeCompleted(now: 0.1)
        XCTAssertTrue(gate.isSettled)
    }

    // 書込み中に別の値を submit したら、その値が送り終わるまで false。
    func testIsSettledWaitsForNewestDesired() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(c, now: 0.1)
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.writeCompleted(now: 0.2), GateAction.write(c))
        XCTAssertFalse(gate.isSettled)
        _ = gate.writeCompleted(now: 0.3)
        XCTAssertTrue(gate.isSettled)
    }

    // keepalive の書込み中は false。
    func testIsNotSettledWhileKeepaliveIsWriting() {
        var gate = sentGate()
        XCTAssertTrue(gate.isSettled)
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertFalse(gate.isSettled)
        _ = gate.writeCompleted(now: 5.1)
        XCTAssertTrue(gate.isSettled)
    }

    // MARK: - 筋書き（§8 の使い方）

    // 回転中に停止を submit して書込みが失敗しても、停止がすぐ送り直されて届く。
    func testStopIsResentAfterFailure() {
        var gate = makeGate()
        XCTAssertEqual(gate.submit(a, now: 0), GateAction.write(a))
        _ = gate.writeCompleted(now: 0.02)
        XCTAssertEqual(gate.submit(c, now: 1), GateAction.write(c))
        XCTAssertEqual(gate.writeFailed(now: 1.02), GateAction.write(c))
        XCTAssertFalse(gate.isSettled)
        XCTAssertEqual(gate.submit(c, now: 1.04), GateAction.none)
        XCTAssertEqual(gate.writeCompleted(now: 1.06), GateAction.none)
        XCTAssertTrue(gate.isSettled)
    }

    // 回転の書込みが打ち切り → reset → idle は必ず write（前に idle を送り終えていても）。
    func testIdleIsWrittenAfterStallAndReset() {
        var gate = makeGate()
        _ = gate.submit(c, now: 0)
        _ = gate.writeCompleted(now: 0)
        XCTAssertEqual(gate.submit(a, now: 1), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 3), GateAction.stalled)
        gate.reset()
        XCTAssertEqual(gate.submit(c, now: 4), GateAction.write(c))
    }

    // 一時停止中に idle を毎周回 submit し続けると、keepalive で出るのは idle だけ。
    func testPausedLoopOnlyWritesIdle() {
        var gate = sentGate()
        var written: [[UInt8]] = []
        for step in 1...600 {                       // 20ms 周期で約 12 秒
            let now = 0.1 + Double(step) * 0.02
            for action in [gate.submit(c, now: now), gate.tick(now: now)] {
                XCTAssertNotEqual(action, GateAction.stalled)
                if case .write(let payload) = action {
                    written.append(payload)
                    XCTAssertEqual(gate.writeCompleted(now: now), GateAction.none)
                }
            }
        }
        XCTAssertEqual(written, [c, c, c])          // 最初の停止と keepalive 2 回
    }
}
