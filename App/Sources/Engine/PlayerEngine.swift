import Foundation
import PlayerCore

// 手順の組み立て（周回）。何を送るかは核の DeviceSession が決める。
// 仕様: docs/spec-app-prototype.md §5
//
// 状態はすべて `queue` の上だけで触る。公開 method は queue へ載せ替える。
// 音の操作（load / play / pause / seek / loops の変更）は main で呼び、読み取りは周回から直接行う。
// queue から main を同期で待たない（終了時は main が queue を待つため）。
final class PlayerEngine {
    let queue: DispatchQueue
    let audio: any AudioPort
    let link: any DeviceLinkPort
    let clock: any ClockPort
    let logger: any LogPort
    let settingsStore: any SettingsPort
    let library: any LibraryPort
    let catalog: DeviceCatalog

    // start() の前に設定する
    /// main で呼ぶ
    var onState: ((EngineState) -> Void)?
    /// 保存済みの機器の名前をつなぐ側へ教える
    var rememberDevice: ((UUID, String) -> Void)?

    // 設定・音・台本
    var settings = AppSettings()
    var audioName: String?
    var scriptName: String?
    var report: ParseReport?
    var routeName = ""
    var userOffset = 0.0
    /// 利用者が再生を望んでいる。中断の後に再開してよいかの判断に使う
    var wantsPlayback = false
    var isInterrupted = false

    // 機器
    var slots: [UUID: DeviceSlot] = [:]
    var bluetoothState = "不明"
    var isScanning = false
    var shutdownCompletion: (() -> Void)?

    var lastError: EngineError?
    var metrics: LoopMetrics
    var lastPublishedAt = 0.0
    var lifecycleObservers: [any NSObjectProtocol] = []
    private var timer: (any DispatchSourceTimer)?

    /// queue は、機器の event が届く queue と同じ物を、動き出す前（initiallyInactive）の状態で渡す。
    /// 設定と event の受け口がそろう前に、Bluetooth の復元の event を処理しないため。start() が動かす
    init(
        queue: DispatchQueue, audio: any AudioPort, link: any DeviceLinkPort, clock: any ClockPort,
        logger: any LogPort, settingsStore: any SettingsPort, library: any LibraryPort,
        catalog: DeviceCatalog
    ) {
        self.queue = queue
        self.audio = audio
        self.link = link
        self.clock = clock
        self.logger = logger
        self.settingsStore = settingsStore
        self.library = library
        self.catalog = catalog
        metrics = LoopMetrics(startedAt: clock.now)
        settings = settingsStore.load()
        for device in settings.knownDevices {
            slots[device.id] = DeviceSlot(
                id: device.id, name: device.name, status: .connecting,
                savedProfileID: device.profileID)
        }
    }

    /// main から1回だけ呼ぶ
    func start() {
        audio.onEvent = { [weak self] event in
            guard let self else { return }
            self.queue.async { self.handleAudioEvent(event) }
        }
        link.onEvent = { [weak self] event in
            self?.handleLinkEvent(event)
        }
        observeAppLifecycle()
        queue.async {
            self.logger.log("ENGINE_START", "周回を始める")
            self.restoreMedia()
            self.connectKnownDevices()
            self.startTimer()
        }
        queue.activate()
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(
            deadline: .now(), repeating: EngineConfig.loopInterval, leeway: EngineConfig.loopLeeway)
        timer.setEventHandler { [weak self] in
            self?.runLoop()
        }
        self.timer = timer
        timer.resume()
    }

    // MARK: 周回

    private func runLoop() {
        let now = clock.now
        measureLoop(now: now)
        let snapshot = makeSnapshot()
        for slot in Array(slots.values) {
            step(slot, snapshot: snapshot, now: now)
        }
        if now - lastPublishedAt >= EngineConfig.statePublishSeconds {
            lastPublishedAt = now
            publishState(snapshot: snapshot)
        }
    }

    private func measureLoop(now: Double) {
        let interval = metrics.recordLoop(now: now)
        if interval > EngineConfig.lateLoopSeconds {
            logger.log("LOOP_LATE", "intervalMs=\(Int((interval * 1000).rounded()))")
        }
        if interval > EngineConfig.suspendedGapSeconds {
            resetSessions()
        }
        if now - metrics.startedAt >= EngineConfig.summarySeconds {
            logger.log("SUMMARY", metrics.summary)
            metrics.startNextPeriod(now: now)
        }
    }

    private func makeSnapshot() -> PlaybackSnapshot {
        PlaybackSnapshot(
            playerTime: audio.currentTime, isPlaying: audio.isAdvancing,
            outputLatency: audio.outputLatency, userOffset: userOffset,
            loopDuration: settings.loops ? audio.duration : nil)
    }

    /// その機器に使う再生の状態。idle に固定している間は「再生していない」にする
    func snapshot(_ snapshot: PlaybackSnapshot, for slot: DeviceSlot) -> PlaybackSnapshot {
        guard slot.isIdlePinned else { return snapshot }
        return PlaybackSnapshot(
            playerTime: snapshot.playerTime, isPlaying: false,
            outputLatency: snapshot.outputLatency, userOffset: snapshot.userOffset,
            loopDuration: snapshot.loopDuration)
    }

    private func step(_ slot: DeviceSlot, snapshot: PlaybackSnapshot, now: Double) {
        if let end = slot.testEndsAt, now >= end { slot.endTest() }
        guard slot.isActive else { return }

        var submitted = false
        do {
            if let action = try slot.session?.step(self.snapshot(snapshot, for: slot), now: now) {
                submitted = true
                slot.stepErrorCode = nil
                perform(action, on: slot)
            }
        } catch {
            let failure = EngineError(error, fallback: "STEP_FAILED")
            if slot.stepErrorCode != failure.code {
                slot.stepErrorCode = failure.code
                fail(failure)
            }
        }

        // idle を渡した後の isSettled だけを「停止が届いた」とみなす。
        guard slot.isIdlePinned else { return }
        let isStopped = submitted && slot.session?.isSettled == true
        if isStopped || now >= slot.disconnectDeadline {
            if !isStopped { logger.log("SETTLE_TIMEOUT", slot.name) }
            finishDisconnect(slot)
        }
    }

    /// 門が返した動作の処理。周回と書込みの結果の両方がここを通る
    func perform(_ action: GateAction, on slot: DeviceSlot) {
        switch action {
        case .none:
            break
        case .write(let bytes):
            guard let profile = slot.session?.profile else { return }
            metrics.writes += 1
            link.write(bytes, to: slot.id, withResponse: profile.writeWithResponse)
        case .stalled:
            metrics.stalls += 1
            logger.log("STALLED", slot.name)
            if slot.isIdlePinned {
                finishDisconnect(slot)
            } else {
                slot.status = .reconnecting
                link.disconnect(slot.id)
                slot.session?.reset()
                link.connect(slot.id)
            }
        }
    }

    func resetSessions() {
        for slot in slots.values {
            slot.session?.reset()
        }
    }

    // MARK: 共通

    func fail(_ error: EngineError) {
        logger.log(error.code, error.message)
        lastError = error
    }

    /// 画面の側で起きた失敗も同じ所に出す
    func reportError(_ error: EngineError) {
        queue.async { self.fail(error) }
    }

    func clearError() {
        queue.async { self.lastError = nil }
    }

    /// 設定の変更と保存はここだけで行う
    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        settings = next
        do {
            try settingsStore.save(next)
        } catch {
            fail(EngineError(error, fallback: "SETTINGS_SAVE_FAILED"))
        }
    }
}
