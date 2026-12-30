import Foundation
import PlayerCore

// 画面と記録に出すエラー。決まったコードと短い説明。
struct EngineError: Error, Equatable {
    let code: String
    let message: String

    init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    /// 核のエラーはそのコードを使い、それ以外は呼ぶ側が決めたコードにする
    init(_ error: any Error, fallback code: String) {
        if let error = error as? ScriptError {
            self.init(code: error.code, message: Self.describe(error))
        } else if let error = error as? DeviceError {
            self.init(code: error.code, message: "機器の定義か命令に誤りがあります")
        } else if let error = error as? EngineError {
            self.init(code: error.code, message: error.message)
        } else {
            self.init(code: code, message: error.localizedDescription)
        }
    }

    private static func describe(_ error: ScriptError) -> String {
        switch error {
        case .emptyScript:
            return "台本に有効な行がありません"
        case .unknownFormat:
            return "知らない形式です"
        case .undetectable(let columnCount):
            return "形式を判定できません（\(columnCount) 列）"
        case .columnMismatch(let expected, let found):
            return "列の数が違います（必要 \(expected)、実際 \(found)）"
        }
    }
}
