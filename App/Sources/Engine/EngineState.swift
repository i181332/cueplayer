import Foundation

// UI へ渡す状態の写し。
struct EngineState: Equatable {
    var isPlaying = false
    var position = 0.0
    var duration = 0.0

    var audioName: String?
    var scriptName: String?
    var scriptFormat: String?
    var skippedLineCount = 0

    var routeName = ""
    var latencyMilliseconds = 0
    var userOffset = 0.0
    var loops = false
    var swap = false

    var bluetoothState = "不明"
    var isScanning = false
    var devices: [DeviceState] = []

    var recentLog: [String] = []
    var lastError: EngineError?
}

struct DeviceState: Equatable, Identifiable {
    let id: UUID
    let name: String
    let status: DeviceStatus
    /// チャンネルの名前。準備完了になるまでは空
    let channelNames: [String]
    /// 今送っている命令の表示。準備完了でなければ nil
    let commandText: String?
}

enum DeviceStatus: String {
    case found = "見つかった"
    case connecting = "接続中"
    case ready = "準備完了"
    case reconnecting = "再接続中"
    case disconnecting = "停止して切断中"
    case disconnected = "切断"
}
