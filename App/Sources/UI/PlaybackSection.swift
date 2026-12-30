import SwiftUI

// 再生の操作と、出力先ごとの調整値。
struct PlaybackSection: View {
    @ObservedObject var model: PlayerViewModel
    /// ドラッグ中の値。nil なら Engine の値を表示する
    @State private var draftPosition: Double?
    @State private var draftOffset: Double?

    var body: some View {
        GroupBox("再生") {
            VStack(alignment: .leading, spacing: 8) {
                Button(model.state.isPlaying ? "一時停止" : "再生") { model.togglePlayback() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.state.audioName == nil)
                positionSlider
                Toggle("1曲ループ", isOn: loops)
                Divider()
                Text("出力先: \(model.state.routeName)")
                Text("遅れ: \(model.state.latencyMilliseconds) ms")
                offsetSlider
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var positionSlider: some View {
        VStack(alignment: .leading, spacing: 4) {
            Slider(
                value: position, in: 0...positionLimit,
                onEditingChanged: { positionEditingChanged($0) })
                .disabled(model.state.audioName == nil)
            Text(positionText)
                .monospacedDigit()
        }
    }

    private var offsetSlider: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(offsetText)
                .monospacedDigit()
            Slider(
                value: offset, in: EngineConfig.userOffsetRange,
                onEditingChanged: { offsetEditingChanged($0) })
        }
    }

    // MARK: 位置

    /// 音が無い時も範囲が空にならないようにする
    private var positionLimit: Double {
        max(model.state.duration, 0.1)
    }

    private var shownPosition: Double {
        min(max(draftPosition ?? model.state.position, 0), positionLimit)
    }

    private var position: Binding<Double> {
        Binding(get: { shownPosition }, set: { draftPosition = $0 })
    }

    private var positionText: String {
        let current = Self.timeText(shownPosition)
        let total = Self.timeText(model.state.duration)
        return "\(current) / \(total)"
    }

    private func positionEditingChanged(_ isEditing: Bool) {
        guard !isEditing, let seconds = draftPosition else { return }
        model.seek(to: seconds)
        draftPosition = nil
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: ループと調整値

    private var loops: Binding<Bool> {
        Binding(get: { model.state.loops }, set: { model.setLoops($0) })
    }

    private var shownOffset: Double {
        draftOffset ?? model.state.userOffset
    }

    private var offset: Binding<Double> {
        Binding(
            get: { shownOffset },
            set: { value in
                draftOffset = value
                model.setUserOffset(value, save: false)
            })
    }

    private var offsetText: String {
        let milliseconds = Int((shownOffset * 1000).rounded())
        return "調整値: \(milliseconds) ms"
    }

    private func offsetEditingChanged(_ isEditing: Bool) {
        guard !isEditing, let seconds = draftOffset else { return }
        model.setUserOffset(seconds, save: true)
        draftOffset = nil
    }
}
