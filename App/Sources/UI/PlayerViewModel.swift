import Combine
import Foundation

// 状態の写しを持ち、操作を Engine へ渡すだけ。
@MainActor
final class PlayerViewModel: ObservableObject {
    @Published var state = EngineState()
    private let engine: PlayerEngine

    init(engine: PlayerEngine) {
        self.engine = engine
        engine.onState = { [weak self] state in
            self?.state = state
        }
    }

    // MARK: 音と台本

    func importAudio(_ url: URL) { engine.importAudio(url) }
    func importScript(_ url: URL) { engine.importScript(url) }

    func importFailed(_ error: any Error) {
        engine.reportError(EngineError(error, fallback: "FILE_PICK_FAILED"))
    }

    // MARK: 再生

    func togglePlayback() {
        if state.isPlaying {
            engine.pause()
        } else {
            engine.play()
        }
    }

    func seek(to seconds: Double) {
        state.position = seconds
        engine.seek(to: seconds)
    }

    func setLoops(_ loops: Bool) {
        state.loops = loops
        engine.setLoops(loops)
    }

    func setUserOffset(_ seconds: Double, save: Bool) {
        state.userOffset = seconds
        engine.setUserOffset(seconds, save: save)
    }

    // MARK: 機器

    func toggleScan() {
        if state.isScanning {
            engine.stopScan()
        } else {
            engine.startScan()
        }
    }

    func connect(_ id: UUID) { engine.connect(id) }
    func disconnect(_ id: UUID) { engine.disconnect(id) }

    func setSwap(_ swap: Bool) {
        state.swap = swap
        engine.setSwap(swap)
    }

    func test(id: UUID, channel: Int, clockwise: Bool) {
        engine.test(id: id, channel: channel, clockwise: clockwise)
    }

    // MARK: エラー

    func clearError() {
        state.lastError = nil
        engine.clearError()
    }
}
