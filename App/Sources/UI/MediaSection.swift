import SwiftUI
import UniformTypeIdentifiers

// 音と台本の取り込み。
struct MediaSection: View {
    @ObservedObject var model: PlayerViewModel
    @State private var target = ImportTarget.audio
    @State private var isImporting = false

    var body: some View {
        GroupBox("音と台本") {
            VStack(alignment: .leading, spacing: 8) {
                Text("音: \(model.state.audioName ?? "未選択")")
                Button("音を選ぶ") { pick(.audio) }
                Divider()
                Text("台本: \(model.state.scriptName ?? "未選択")")
                if let format = model.state.scriptFormat {
                    Text("形式: \(format)")
                    Text("飛ばした行: \(model.state.skippedLineCount)")
                }
                Button("台本を選ぶ") { pick(.script) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 1つの View に fileImporter を2つ付けると片方しか効かないことがあるので、1つを使い分ける。
        .fileImporter(isPresented: $isImporting, allowedContentTypes: target.contentTypes) { result in
            finish(result)
        }
    }

    private func pick(_ target: ImportTarget) {
        self.target = target
        isImporting = true
    }

    private func finish(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            switch target {
            case .audio: model.importAudio(url)
            case .script: model.importScript(url)
            }
        case .failure(let error):
            model.importFailed(error)
        }
    }
}

private enum ImportTarget {
    case audio
    case script

    var contentTypes: [UTType] {
        switch self {
        case .audio: return [.audio]
        case .script: return [.commaSeparatedText, .plainText]
        }
    }
}
