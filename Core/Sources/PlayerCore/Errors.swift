public enum ScriptError: Error, Equatable, Sendable {
    case emptyScript
    case unknownFormat
    case undetectable(columnCount: Int)
    case columnMismatch(expected: Int, found: Int)

    public var code: String {
        switch self {
        case .emptyScript: return "EMPTY_SCRIPT"
        case .unknownFormat: return "UNKNOWN_FORMAT"
        case .undetectable: return "UNDETECTABLE_FORMAT"
        case .columnMismatch: return "COLUMN_MISMATCH"
        }
    }
}

public enum DeviceError: Error, Equatable, Sendable {
    case unknownEncoder(String)
    case missingParam(String)
    case channelMismatch(expected: Int, found: Int)
    case unsupportedCommand
    case invalidCatalog

    public var code: String {
        switch self {
        case .unknownEncoder: return "UNKNOWN_ENCODER"
        case .missingParam: return "MISSING_PARAM"
        case .channelMismatch: return "CHANNEL_MISMATCH"
        case .unsupportedCommand: return "UNSUPPORTED_COMMAND"
        case .invalidCatalog: return "INVALID_CATALOG"
        }
    }
}
