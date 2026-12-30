import Foundation
import PlayerCore

// UI へ渡す写しの作成。
extension PlayerEngine {
    func publishState(snapshot: PlaybackSnapshot) {
        let state = makeState(snapshot: snapshot)
        DispatchQueue.main.async { self.onState?(state) }
    }

    private func makeState(snapshot: PlaybackSnapshot) -> EngineState {
        var state = EngineState()
        state.isPlaying = snapshot.isPlaying
        state.position = snapshot.playerTime
        state.duration = audio.duration

        state.audioName = audioName
        state.scriptName = scriptName
        if let report {
            let id = report.script.formatID
            state.scriptFormat = ScriptFormatRegistry.standard.format(id: id)?.displayName ?? id
            state.skippedLineCount = report.skippedLines.count
        }

        state.routeName = routeName
        state.latencyMilliseconds = Int((snapshot.outputLatency * 1000).rounded())
        state.userOffset = userOffset
        state.loops = settings.loops
        state.swap = settings.swap

        state.bluetoothState = bluetoothState
        state.isScanning = isScanning
        state.devices = slots.values
            .map { makeDeviceState($0, snapshot: snapshot) }
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }

        state.recentLog = logger.recent(EngineConfig.recentLogLines)
        state.lastError = lastError
        return state
    }

    private func makeDeviceState(_ slot: DeviceSlot, snapshot: PlaybackSnapshot) -> DeviceState {
        var names: [String] = []
        var text: String?
        if slot.isActive, let session = slot.session {
            names = Self.channelNames(count: session.profile.channelCount)
            let commands = session.desiredCommands(self.snapshot(snapshot, for: slot))
            text = zip(names, commands)
                .map { name, command in "\(name): \(Self.describe(command))" }
                .joined(separator: " / ")
        }
        return DeviceState(
            id: slot.id, name: slot.name, status: slot.status, channelNames: names, commandText: text)
    }

    private static func channelNames(count: Int) -> [String] {
        switch count {
        case 1: return ["回転"]
        case 2: return ["左", "右"]
        default: return (0..<count).map { "チャンネル \($0 + 1)" }
        }
    }

    private static func describe(_ command: ActuatorCommand) -> String {
        switch command {
        case .rotate(let speed, let clockwise):
            if speed == 0 { return "停止" }
            return clockwise ? "時計回り \(speed)" : "反時計回り \(speed)"
        }
    }
}
