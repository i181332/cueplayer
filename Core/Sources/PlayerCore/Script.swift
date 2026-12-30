public struct ScriptRow: Equatable, Sendable {
    public let time: Double  // 秒
    public let commands: [ActuatorCommand]  // 台本のチャンネル順（左, 右）

    public init(time: Double, commands: [ActuatorCommand]) {
        self.time = time
        self.commands = commands
    }
}

public struct Script: Equatable, Sendable {
    public let formatID: String
    public let channelCount: Int
    public let rows: [ScriptRow]  // time の昇順

    public init(formatID: String, channelCount: Int, rows: [ScriptRow]) {
        self.formatID = formatID
        self.channelCount = channelCount
        self.rows = rows
    }
}
