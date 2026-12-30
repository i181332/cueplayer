public struct ScriptFormatRegistry: Sendable {
    public let all: [ScriptFormat]

    public init(_ formats: [ScriptFormat]) {
        all = formats
    }

    public func format(id: String) -> ScriptFormat? {
        all.first { $0.id == id }
    }

    // 列数が一致する形式のうち、登録の順で最初の物（順番が優先順位）。
    public func detect(columnCount: Int) -> ScriptFormat? {
        all.first { $0.columnCount == columnCount }
    }

    // 形式の追加は、この一覧に 1 つ足す。
    public static let standard = ScriptFormatRegistry([
        .rotation(id: "A10CycloneSA_UFOSA", displayName: "A10 Cyclone SA / UFO SA", channelCount: 1),
        .rotation(id: "UFO_TW", displayName: "UFO TW", channelCount: 2),
    ])
}
