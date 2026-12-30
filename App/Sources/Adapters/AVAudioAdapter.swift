import AVFoundation
import Foundation
import MediaPlayer

/// AVAudioPlayer と AVAudioSession。状態は queue の上だけで触り、外への通知は main で呼ぶ。
/// queue から main を待つことはしない（main から queue を待つので固まる）。
final class AVAudioAdapter: NSObject, AudioPort {
    private static let loopForever = -1
    private static let noRoute = "none"

    private let queue = DispatchQueue(label: "com.hhll.cueplayer.audio", qos: .userInitiated)
    private let session = AVAudioSession.sharedInstance()

    private var player: AVAudioPlayer?
    private var isInterrupted = false
    private var loopsEnabled = false
    private var eventHandler: ((AudioEvent) -> Void)?
    private var remoteCommandHandler: ((Bool) -> Void)?

    override init() {
        super.init()
        observeSession()
        registerRemoteCommands()
    }

    // MARK: AudioPort

    var onEvent: ((AudioEvent) -> Void)? {
        get { queue.sync { eventHandler } }
        set { queue.sync { eventHandler = newValue } }
    }

    /// ロック画面などの操作で再生（true）／一時停止（false）した後に、main で呼ぶ。
    var onRemoteCommand: ((Bool) -> Void)? {
        get { queue.sync { remoteCommandHandler } }
        set { queue.sync { remoteCommandHandler = newValue } }
    }

    func load(url: URL) throws {
        try queue.sync {
            let loaded = try makePlayer(url: url)
            player?.delegate = nil
            player?.stop()
            player = loaded
            updateNowPlaying()
        }
    }

    func play() {
        queue.sync { _ = start() }
    }

    func pause() {
        queue.sync { stopAdvancing() }
    }

    func seek(to seconds: Double) {
        queue.sync {
            guard let player, seconds.isFinite else { return }
            player.currentTime = min(max(0, seconds), player.duration)
            updateNowPlaying()
        }
    }

    var currentTime: Double { queue.sync { player?.currentTime ?? 0 } }

    var duration: Double { queue.sync { player?.duration ?? 0 } }

    var isAdvancing: Bool { queue.sync { isAdvancingNow } }

    var outputLatency: Double { session.outputLatency }

    var routeName: String {
        guard let output = session.currentRoute.outputs.first else { return Self.noRoute }
        return "\(output.portType.rawValue):\(output.portName)"
    }

    var loops: Bool {
        get { queue.sync { loopsEnabled } }
        set {
            queue.sync {
                loopsEnabled = newValue
                player?.numberOfLoops = numberOfLoops
            }
        }
    }

    // MARK: queue の上

    private var isAdvancingNow: Bool { !isInterrupted && player?.isPlaying == true }

    private var numberOfLoops: Int { loopsEnabled ? Self.loopForever : 0 }

    private func makePlayer(url: URL) throws -> AVAudioPlayer {
        do {
            try session.setCategory(.playback, mode: .default)
        } catch {
            throw AdapterError(code: "AUDIO_SESSION_FAILED", detail: error.codeLabel)
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.numberOfLoops = numberOfLoops
            return player
        } catch {
            throw AdapterError(code: "AUDIO_LOAD_FAILED", detail: error.codeLabel)
        }
    }

    private func start() -> Bool {
        guard let player else {
            emit(.failed("AUDIO_NOT_LOADED"))
            return false
        }
        do {
            try session.setActive(true)
        } catch {
            emit(.failed("AUDIO_SESSION_FAILED: \(error.codeLabel)"))
            return false
        }
        guard player.play() else {
            emit(.failed("AUDIO_PLAY_FAILED"))
            return false
        }
        // 中断の「終わり」は必ず届くとは限らない。鳴らせたなら中断は終わっている。
        isInterrupted = false
        updateNowPlaying()
        return true
    }

    private func stopAdvancing() {
        player?.pause()
        updateNowPlaying()
    }

    private func emit(_ event: AudioEvent) {
        let handler = eventHandler
        DispatchQueue.main.async { handler?(event) }
    }

    private func updateNowPlaying() {
        var info: [String: Any]?
        if let player {
            info = [
                MPMediaItemPropertyTitle: player.url?.deletingPathExtension().lastPathComponent ?? "",
                MPMediaItemPropertyPlaybackDuration: player.duration,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
                MPNowPlayingInfoPropertyPlaybackRate: isAdvancingNow ? 1.0 : 0.0,
            ]
        }
        let latest = info
        DispatchQueue.main.async { MPNowPlayingInfoCenter.default().nowPlayingInfo = latest }
    }

    // MARK: AVAudioSession の通知（届く thread は通知ごとに違うので、queue に載せ替える）

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(
            self, selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(
            self, selector: #selector(handleMediaServicesReset(_:)),
            name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return }
        let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)

        queue.async {
            switch type {
            case .began:
                self.isInterrupted = true
                self.stopAdvancing()
                self.emit(.interruptionBegan)
            case .ended:
                self.isInterrupted = false
                self.emit(.interruptionEnded(shouldResume: shouldResume))
            @unknown default:
                break
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
        let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
        queue.async {
            if reason == .oldDeviceUnavailable { self.stopAdvancing() }
            self.emit(.routeChanged(self.routeName))
        }
    }

    /// iOS の音の daemon が作り直されると、それまでの player は使えない。同じ曲を同じ位置で作り直し、止めたまま知らせる。
    @objc private func handleMediaServicesReset(_ notification: Notification) {
        queue.async {
            guard let old = self.player, let url = old.url else { return }
            let position = old.currentTime
            old.delegate = nil
            self.isInterrupted = false
            do {
                let rebuilt = try self.makePlayer(url: url)
                rebuilt.currentTime = position
                self.player = rebuilt
            } catch {
                self.player = nil
            }
            self.updateNowPlaying()
            self.emit(.failed("MEDIA_SERVICES_RESET"))
        }
    }

    // MARK: ロック画面の操作

    private enum RemoteCommand {
        case play, pause, toggle
    }

    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        register(center.playCommand, as: .play)
        register(center.pauseCommand, as: .pause)
        register(center.togglePlayPauseCommand, as: .toggle)
    }

    private func register(_ command: MPRemoteCommand, as kind: RemoteCommand) {
        command.isEnabled = true
        _ = command.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            return self.perform(kind)
        }
    }

    private func perform(_ command: RemoteCommand) -> MPRemoteCommandHandlerStatus {
        queue.sync {
            guard player != nil else { return .noSuchContent }
            let shouldPlay: Bool
            switch command {
            case .play: shouldPlay = true
            case .pause: shouldPlay = false
            case .toggle: shouldPlay = !isAdvancingNow
            }
            if shouldPlay {
                guard start() else { return .commandFailed }
            } else {
                stopAdvancing()
            }
            let handler = remoteCommandHandler
            DispatchQueue.main.async { handler?(shouldPlay) }
            return .success
        }
    }
}

// MARK: AVAudioPlayerDelegate

// この protocol は SDK で @MainActor。宣言の行で準拠すると class 全体が MainActor になり、
// Engine の queue から呼べなくなる。extension に分け、各 method を nonisolated にする（SE-0449 の例と同じ形）。
extension AVAudioAdapter: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        queue.async {
            guard player === self.player else { return }  // 読み込み直す前の曲の通知
            self.updateNowPlaying()
            self.emit(flag ? .finished : .failed("AUDIO_DECODE_FAILED"))
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let label = error?.codeLabel ?? "unknown"
        queue.async {
            guard player === self.player else { return }
            self.updateNowPlaying()
            self.emit(.failed("AUDIO_DECODE_FAILED: \(label)"))
        }
    }
}
