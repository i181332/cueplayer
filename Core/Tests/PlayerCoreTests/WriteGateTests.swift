import PlayerCore
import XCTest

// 仕様 §7（書込みの門）。
final class WriteGateTests: XCTestCase {
    private let a: [UInt8] = [0x01, 0x01, 0xB2]
    private let b: [UInt8] = [0x01, 0x01, 0x32]
    private let c: [UInt8] = [0x01, 0x01, 0x80]

    private func makeGate(keepalive: Double = 5.0, timeout: Double = 2.0) -> WriteGate {
        WriteGate(keepaliveSeconds: keepalive, writeTimeoutSeconds: timeout)
    }

    // a を時刻 0 に送り終えた状態。
    private func sentGate() -> WriteGate {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.writeCompleted(now: 0)
        return gate
    }

    // 最初の submit は write。
    func testFirstSubmitWrites() {
        var gate = makeGate()
        XCTAssertEqual(gate.submit(a, now: 0), GateAction.write(a))
    }

    // 書き終えた後、同じ値は none。違う値は write。
    func testSameAsLastSentIsNone() {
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

    // 書込み中に 3 回 submit すると、完了時に最後の 1 つだけ出る。
    func testOnlyLatestPendingIsWritten() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        _ = gate.submit(a, now: 0.2)
        _ = gate.submit(c, now: 0.3)
        XCTAssertEqual(gate.writeCompleted(now: 0.4), GateAction.write(c))
        XCTAssertEqual(gate.writeCompleted(now: 0.5), GateAction.none)
    }

    // 覚えた値が今送り終えた物と同じなら none。
    func testPendingEqualToSentIsNone() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        _ = gate.submit(a, now: 0.2)
        XCTAssertEqual(gate.writeCompleted(now: 0.3), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 0.4), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 0.5), GateAction.write(b))
    }

    // 覚えた値が無ければ none。書込み中は解ける。
    func testCompleteWithoutPendingIsNone() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.writeCompleted(now: 0.1), GateAction.none)
        XCTAssertEqual(gate.submit(b, now: 0.2), GateAction.write(b))
    }

    // 覚えた値を書いた後は、それが最後に送った物で、書込み中。
    func testPendingWriteBecomesInFlightAndLastSent() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        XCTAssertEqual(gate.writeCompleted(now: 0.2), GateAction.write(b))
        XCTAssertEqual(gate.submit(c, now: 0.3), GateAction.none)
        XCTAssertEqual(gate.writeCompleted(now: 0.4), GateAction.write(c))
        XCTAssertEqual(gate.writeCompleted(now: 0.5), GateAction.none)
        XCTAssertEqual(gate.submit(c, now: 0.6), GateAction.none)
    }

    // 何も送っていなければ tick は none。
    func testTickBeforeAnySubmitIsNone() {
        var gate = makeGate()
        XCTAssertEqual(gate.tick(now: 0), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // keepalive: 4.99 秒は none、5.0 秒ちょうどで再送。
    func testKeepaliveBoundary() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 4.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
    }

    // 再送も書込み中になり、次の keepalive は再送から数える。
    func testKeepaliveRepeats() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.writeCompleted(now: 5.0), GateAction.none)
        XCTAssertEqual(gate.tick(now: 5.1), GateAction.none)
        XCTAssertEqual(gate.tick(now: 9.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 10.0), GateAction.write(a))
    }

    // 再送中の submit は覚えて、完了時に出す。
    func testSubmitDuringKeepaliveIsPending() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.submit(b, now: 5.1), GateAction.none)
        XCTAssertEqual(gate.writeCompleted(now: 5.2), GateAction.write(b))
    }

    // 書込み中は keepalive の時間が過ぎても再送しない。
    func testNoKeepaliveWhileWriting() {
        var gate = makeGate(keepalive: 5, timeout: 10)
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.tick(now: 6), GateAction.none)
    }

    // 打ち切りの手前は none、過ぎたら stalled を 1 回だけ。
    func testStalledOnlyOnce() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        XCTAssertEqual(gate.tick(now: 1.99), GateAction.none)
        XCTAssertEqual(gate.tick(now: 2.01), GateAction.stalled)
        XCTAssertEqual(gate.tick(now: 2.02), GateAction.none)
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // 打ち切りは覚えた値を送る時点から数える。
    func testTimeoutRestartsForPendingWrite() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.5)
        XCTAssertEqual(gate.writeCompleted(now: 1.5), GateAction.write(b))
        XCTAssertEqual(gate.tick(now: 3.49), GateAction.none)
        XCTAssertEqual(gate.tick(now: 3.51), GateAction.stalled)
    }

    // keepalive の再送も打ち切りの対象。
    func testKeepaliveWriteCanStall() {
        var gate = sentGate()
        XCTAssertEqual(gate.tick(now: 5.0), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 7.01), GateAction.stalled)
    }

    // reset の後は同じ値でも write。
    func testResetForgetsLastSent() {
        var gate = sentGate()
        gate.reset()
        XCTAssertEqual(gate.submit(a, now: 1), GateAction.write(a))
    }

    // reset の後は何も送っていない扱い。
    func testResetStopsKeepalive() {
        var gate = sentGate()
        gate.reset()
        XCTAssertEqual(gate.tick(now: 100), GateAction.none)
    }

    // reset は書込み中と覚えた値も忘れる。stalled の後も使える。
    func testResetAfterStall() {
        var gate = makeGate()
        _ = gate.submit(a, now: 0)
        _ = gate.submit(b, now: 0.1)
        XCTAssertEqual(gate.tick(now: 3), GateAction.stalled)
        gate.reset()
        XCTAssertEqual(gate.writeCompleted(now: 3.1), GateAction.none)
        XCTAssertEqual(gate.submit(a, now: 4), GateAction.write(a))
        XCTAssertEqual(gate.tick(now: 6.01), GateAction.stalled)
    }
}
