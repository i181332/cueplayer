import Foundation

// 周回の実測。要約の区切りごとに数え直す。
struct LoopMetrics {
    private(set) var startedAt: Double
    private(set) var maxInterval = 0.0
    private var lastLoopAt: Double?
    var writes = 0
    var failures = 0
    var stalls = 0

    init(startedAt: Double) {
        self.startedAt = startedAt
    }

    /// 前の周回からの間隔（秒）を返す。最初の周回は 0
    mutating func recordLoop(now: Double) -> Double {
        let interval = now - (lastLoopAt ?? now)
        lastLoopAt = now
        maxInterval = max(maxInterval, interval)
        return interval
    }

    mutating func startNextPeriod(now: Double) {
        startedAt = now
        maxInterval = 0
        writes = 0
        failures = 0
        stalls = 0
    }

    var summary: String {
        let milliseconds = Int((maxInterval * 1000).rounded())
        return "writes=\(writes) failures=\(failures) stalls=\(stalls) maxIntervalMs=\(milliseconds)"
    }
}
