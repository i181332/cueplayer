public struct ScriptFormat: Sendable {
    public let id: String
    public let displayName: String
    public let columnCount: Int  // 時刻の列を含む
    public let timeUnit: Double  // 時刻の列に掛けて秒にする値
    public let channelCount: Int
    public let decode: @Sendable ([Double]) -> [ActuatorCommand]?  // 時刻を除いた列 → 命令。範囲外は nil

    public init(
        id: String, displayName: String, columnCount: Int, timeUnit: Double, channelCount: Int,
        decode: @escaping @Sendable ([Double]) -> [ActuatorCommand]?
    ) {
        self.id = id
        self.displayName = displayName
        self.columnCount = columnCount
        self.timeUnit = timeUnit
        self.channelCount = channelCount
        self.decode = decode
    }
}
