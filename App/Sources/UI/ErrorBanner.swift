import SwiftUI

// エラーのコードと短い説明。
struct ErrorBanner: View {
    let error: EngineError

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(error.code)
                .font(.headline)
            Text(error.message)
        }
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
