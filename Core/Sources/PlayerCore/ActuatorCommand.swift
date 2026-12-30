// 機器への命令。系統が増えたら case を足す。
public enum ActuatorCommand: Equatable, Sendable {
    case rotate(speed: Int, clockwise: Bool)  // speed は 0...100

    // 同じ種類の停止。
    public var stopped: ActuatorCommand {
        switch self {
        case .rotate: return .rotate(speed: 0, clockwise: false)
        }
    }
}
