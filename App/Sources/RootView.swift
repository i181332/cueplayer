import SwiftUI

// UI の入口。確認用の1枚の画面。
struct RootView: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let error = model.state.lastError {
                    ErrorBanner(error: error)
                    Button("エラーを消す") { model.clearError() }
                }
                MediaSection(model: model)
                PlaybackSection(model: model)
                DeviceSection(model: model)
                LogSection(lines: model.state.recentLog)
            }
            .padding()
        }
    }
}
