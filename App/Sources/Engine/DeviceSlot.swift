import Foundation
import PlayerCore

// Engine が持つ機器1台ぶんの状態。Engine の queue だけが触る。
// 参照型にして、書込みの中から完了の通知が戻って来ても（応答なしの機器）写しの食い違いを起こさない。
final class DeviceSlot {
    let id: UUID
    var name: String
    var status: DeviceStatus
    /// 保存してあった profile の id。名前で引けない時に使う
    var savedProfileID: String?
    var session: DeviceSession?
    var testEndsAt: Double?
    /// 自分から切る時に、停止が届くのを待つ期限
    var disconnectDeadline = 0.0
    /// 直前の周回で step が投げたコード。同じエラーを毎周記録しないために持つ
    var stepErrorCode: String?

    init(id: UUID, name: String, status: DeviceStatus, savedProfileID: String? = nil) {
        self.id = id
        self.name = name
        self.status = status
        self.savedProfileID = savedProfileID
    }

    /// 切断を待つ間は、音の状態に関係なく idle に固定する
    var isIdlePinned: Bool { status == .disconnecting }

    /// 周回に入れる（つながっていて書ける）
    var isActive: Bool { status == .ready || status == .disconnecting }

    func endTest() {
        testEndsAt = nil
        session?.manualOverride = nil
    }
}
