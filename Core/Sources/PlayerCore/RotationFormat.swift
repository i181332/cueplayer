// 回転の形式: 時刻（1/10 秒）の後に、チャンネルごとの「向き, 速さ」が並ぶ。
extension ScriptFormat {
    static func rotation(id: String, displayName: String, channelCount: Int) -> ScriptFormat {
        let valueCount = channelCount * 2
        return ScriptFormat(
            id: id, displayName: displayName, columnCount: 1 + valueCount, timeUnit: 0.1,
            channelCount: channelCount
        ) { values in
            guard values.count == valueCount else { return nil }
            var commands: [ActuatorCommand] = []
            for start in stride(from: 0, to: valueCount, by: 2) {
                // 向きは 1 が時計回り、0 が反時計回り。どちらも整数値だけを受ける。
                guard let direction = Int(exactly: values[start]), (0...1).contains(direction),
                      let speed = Int(exactly: values[start + 1]), (0...100).contains(speed)
                else { return nil }
                commands.append(.rotate(speed: speed, clockwise: direction == 1))
            }
            return commands
        }
    }
}
