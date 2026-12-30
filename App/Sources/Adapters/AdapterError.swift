import Foundation

/// Adapters が投げるエラー。画面には code と短い説明を出す。
struct AdapterError: LocalizedError, Equatable {
    let code: String
    let detail: String

    var errorDescription: String? { "\(code): \(detail)" }
}

extension Error {
    /// 記録に出せる形（localizedDescription は file 名や path を含むことがあるので使わない）
    var codeLabel: String {
        let error = self as NSError
        return "\(error.domain):\(error.code)"
    }
}
