public enum SyncClock {
    // loopDuration は 1 曲ループ中の曲の長さ。ループの継ぎ目では、耳にはまだ前の周の末尾が聞こえている。
    public static func scriptTime(
        playerTime: Double, outputLatency: Double, userOffset: Double, loopDuration: Double? = nil
    ) -> Double {
        let time = playerTime - outputLatency + userOffset
        guard time < 0, let loopDuration, loopDuration > 0 else { return time }
        return time + loopDuration
    }
}
