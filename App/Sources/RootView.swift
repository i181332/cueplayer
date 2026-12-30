import PlayerCore
import SwiftUI

struct RootView: View {
    let launchLogError: String?

    var body: some View {
        VStack(spacing: 12) {
            Text("CuePlayer")
                .font(.largeTitle)
            Text(PlayerCore.version)
            Text("導入の確認用")
            if let launchLogError {
                Text("起動記録の書込みに失敗: \(launchLogError)")
                    .foregroundStyle(.red)
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
