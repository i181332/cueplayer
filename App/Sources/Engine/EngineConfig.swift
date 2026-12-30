import Foundation

// Engine の数値。時間は秒（Dispatch に渡す物だけ DispatchTimeInterval）。
enum EngineConfig {
    static let queueLabel = "com.hhll.cueplayer.engine"

    // 周回
    static let loopInterval = DispatchTimeInterval.milliseconds(20)
    static let loopLeeway = DispatchTimeInterval.milliseconds(2)
    static let statePublishSeconds = 0.25
    static let lateLoopSeconds = 0.1
    static let summarySeconds = 60.0
    /// 周回がこれより長く空いたら、アプリが中断されていたとみなす
    static let suspendedGapSeconds = 1.0

    // 自分から切る時に、停止が届くのを待つ上限
    static let settleTimeoutSeconds = 0.5
    /// 終了の通知で main を待たせる時に、切断の手続きのぶんとして足す余裕
    static let shutdownMarginSeconds = 0.2

    // 機器のテスト
    static let testSpeed = 30
    static let testSeconds = 1.0

    // 調整値の範囲（秒）
    static let userOffsetRange: ClosedRange<Double> = -0.5...0.5

    static let recentLogLines = 20
}
