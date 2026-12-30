import Foundation
import PlayerCore

// 機器: つなぐ・切る・テスト・機器の event。
extension PlayerEngine {
    // MARK: 操作（どの thread からでも呼べる）

    func startScan() {
        queue.async {
            self.isScanning = true
            self.link.startScan()
        }
    }

    func stopScan() {
        queue.async {
            guard self.isScanning else { return }
            self.isScanning = false
            self.link.stopScan()
        }
    }

    func connect(_ id: UUID) {
        queue.async {
            guard let slot = self.slots[id] else { return }
            guard slot.status == .found || slot.status == .disconnected else { return }
            slot.status = .connecting
            self.link.connect(id)
        }
    }

    func disconnect(_ id: UUID) {
        queue.async {
            guard let slot = self.slots[id] else { return }
            self.beginDisconnect(slot)
        }
    }

    func setSwap(_ swap: Bool) {
        queue.async {
            self.updateSettings { $0.swap = swap }
            for slot in self.slots.values {
                slot.session?.swap = swap
            }
        }
    }

    /// 1チャンネルだけを短い時間回す。戻すのは周回
    func test(id: UUID, channel: Int, clockwise: Bool) {
        queue.async {
            guard let slot = self.slots[id], slot.status == .ready,
                  let channelCount = slot.session?.profile.channelCount,
                  (0..<channelCount).contains(channel)
            else { return }
            let command = ActuatorCommand.rotate(speed: EngineConfig.testSpeed, clockwise: clockwise)
            var commands = Array(repeating: command.stopped, count: channelCount)
            commands[channel] = command
            slot.session?.manualOverride = commands
            slot.testEndsAt = self.clock.now + EngineConfig.testSeconds
        }
    }

    // MARK: 起動時

    func connectKnownDevices() {
        for device in settings.knownDevices {
            rememberDevice?(device.id, device.name)
            // Bluetooth の復元で、先に準備完了になっていることがある。
            guard slots[device.id]?.status != .ready else { continue }
            link.connect(device.id)
        }
    }

    // MARK: 切断

    /// 動いている機器は、停止が届くのを周回で待ってから切る
    func beginDisconnect(_ slot: DeviceSlot) {
        if slot.status == .ready {
            slot.endTest()
            slot.status = .disconnecting
            slot.disconnectDeadline = clock.now + EngineConfig.settleTimeoutSeconds
        } else if slot.status != .disconnecting {
            finishDisconnect(slot)
        }
    }

    func finishDisconnect(_ slot: DeviceSlot) {
        slot.status = .disconnected
        link.disconnect(slot.id)
        slot.session?.reset()
        completeShutdownIfDone()
    }

    // MARK: event（queue の上で届く）

    func handleLinkEvent(_ event: DeviceLinkEvent) {
        switch event {
        case .bluetoothState(let state):
            bluetoothState = state
            logger.log("BLUETOOTH_STATE", state)
        case .discovered(let id, let name):
            if let slot = slots[id] {
                slot.name = name
            } else {
                slots[id] = DeviceSlot(id: id, name: name, status: .found)
            }
        case .ready(let id, let name):
            deviceReady(id: id, name: name)
        case .disconnected(let id, let reason):
            deviceDisconnected(id: id, reason: reason)
        case .writeCompleted(let id):
            guard let slot = slots[id],
                  let action = slot.session?.writeCompleted(now: clock.now)
            else { return }
            perform(action, on: slot)
        case .writeFailed(let id, let reason):
            metrics.failures += 1
            guard let slot = slots[id] else { return }
            logger.log("WRITE_FAILED", "\(slot.name) \(reason)")
            guard let action = slot.session?.writeFailed(now: clock.now) else { return }
            perform(action, on: slot)
        }
    }

    private func deviceReady(id: UUID, name: String) {
        let slot = slots[id] ?? DeviceSlot(id: id, name: name, status: .connecting)
        slots[id] = slot
        // 切ると決めた後に届いた接続は受けない。
        if slot.status == .disconnected || slot.status == .disconnecting {
            finishDisconnect(slot)
            return
        }
        do {
            let profile = try prepareSession(of: slot, name: name)
            slot.name = name
            slot.status = .ready
            logger.log("DEVICE_READY", "\(name) \(profile.id)")
            rememberKnownDevice(KnownDevice(id: id, profileID: profile.id, name: name))
        } catch {
            fail(EngineError(error, fallback: "SESSION_FAILED"))
            finishDisconnect(slot)
        }
    }

    private func prepareSession(of slot: DeviceSlot, name: String) throws -> DeviceProfile {
        if let profile = slot.session?.profile {
            slot.session?.reset()
            return profile
        }
        let saved = slot.savedProfileID.flatMap { catalog.profile(id: $0) }
        guard let profile = catalog.profile(advertisedName: name) ?? saved else {
            throw EngineError(code: "UNKNOWN_DEVICE", message: "定義に無い機器です: \(name)")
        }
        var session = try DeviceSession(profile: profile)
        session.script = report?.script
        session.swap = settings.swap
        slot.session = session
        return profile
    }

    private func rememberKnownDevice(_ device: KnownDevice) {
        updateSettings { settings in
            if let index = settings.knownDevices.firstIndex(where: { $0.id == device.id }) {
                settings.knownDevices[index] = device
            } else {
                settings.knownDevices.append(device)
            }
        }
    }

    private func deviceDisconnected(id: UUID, reason: String?) {
        guard let slot = slots[id] else { return }
        logger.log("DEVICE_DISCONNECTED", "\(slot.name) \(reason ?? "")")
        slot.session?.reset()
        switch slot.status {
        case .disconnecting:
            finishDisconnect(slot)
        case .connecting, .ready, .reconnecting:
            slot.status = .reconnecting
        case .found, .disconnected:
            break
        }
    }
}
