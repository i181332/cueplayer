public enum SyncClock {
    public static func scriptTime(playerTime: Double, outputLatency: Double, userOffset: Double) -> Double {
        playerTime - outputLatency + userOffset
    }
}
