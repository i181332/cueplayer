// ある瞬間の再生の写し。周回のたびに呼ぶ側が作る。
public struct PlaybackSnapshot: Equatable, Sendable {
    public let playerTime: Double
    public let isPlaying: Bool  // 音が実際に進んでいる
    public let outputLatency: Double
    public let userOffset: Double
    public let loopDuration: Double?  // 1 曲ループ中の曲の長さ

    public init(playerTime: Double, isPlaying: Bool, outputLatency: Double, userOffset: Double, loopDuration: Double?) {
        self.playerTime = playerTime
        self.isPlaying = isPlaying
        self.outputLatency = outputLatency
        self.userOffset = userOffset
        self.loopDuration = loopDuration
    }
}
