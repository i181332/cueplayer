// 機器 1 台ぶんの「今の状態を決めて門に通す」。呼ぶ側は周回のたびに step を呼ぶ。
public struct DeviceSession: Sendable {
    public let profile: DeviceProfile
    public var script: Script?  // この機器に割り当てた台本。nil なら常に idle
    public var swap = false  // 左右反転
    public var manualOverride: [ActuatorCommand]?  // 機器のテスト用。nil でなければ台本より優先

    private let encoder: any CommandEncoder
    private var gate: WriteGate

    public init(
        profile: DeviceProfile, encoders: EncoderRegistry = .standard,
        writeTimeoutSeconds: Double = WriteGate.defaultWriteTimeoutSeconds,
        maxConsecutiveFailures: Int = WriteGate.defaultMaxConsecutiveFailures
    ) throws {
        self.profile = profile
        encoder = try encoders.encoder(for: profile)
        gate = WriteGate(
            keepaliveSeconds: profile.keepaliveSeconds, writeTimeoutSeconds: writeTimeoutSeconds,
            maxConsecutiveFailures: maxConsecutiveFailures)
    }

    public var isSettled: Bool { gate.isSettled }

    // step が使う「今の状態」。
    public func desiredCommands(_ snapshot: PlaybackSnapshot) -> [ActuatorCommand] {
        if let manualOverride { return manualOverride }
        return ChannelMapper.map(
            scriptCommands(snapshot), deviceChannels: profile.channelCount, swap: swap, idle: encoder.idleCommand)
    }

    // 返す動作は最大 1 つ。throw する時は門の状態を変えない。
    public mutating func step(_ snapshot: PlaybackSnapshot, now: Double) throws -> GateAction {
        let commands = desiredCommands(snapshot)
        guard commands.count == profile.channelCount else {
            throw DeviceError.channelMismatch(expected: profile.channelCount, found: commands.count)
        }
        let action = gate.submit(try encoder.encode(commands), now: now)
        return action == GateAction.none ? gate.tick(now: now) : action
    }

    public mutating func writeCompleted(now: Double) -> GateAction {
        gate.writeCompleted(now: now)
    }

    public mutating func writeFailed(now: Double) -> GateAction {
        gate.writeFailed(now: now)
    }

    public mutating func reset() {
        gate.reset()
    }

    // 今の位置の台本の行。再生していない・台本がない・最初の行より前は nil。
    private func scriptCommands(_ snapshot: PlaybackSnapshot) -> [ActuatorCommand]? {
        guard snapshot.isPlaying, let script else { return nil }
        let time = SyncClock.scriptTime(
            playerTime: snapshot.playerTime, outputLatency: snapshot.outputLatency,
            userOffset: snapshot.userOffset, loopDuration: snapshot.loopDuration)
        return ScriptCursor.index(at: time, in: script).map { script.rows[$0].commands }
    }
}
