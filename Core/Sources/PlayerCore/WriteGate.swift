public enum GateAction: Equatable, Sendable {
    case none
    case write([UInt8])
    case stalled
}

// 機器 1 台につき 1 つ。書込みは溜めず、最新の望みを 1 つだけ持つ。時刻は呼ぶ側が渡す。
public struct WriteGate: Equatable, Sendable {
    public static let defaultKeepaliveSeconds = 5.0
    public static let defaultWriteTimeoutSeconds = 2.0
    public static let defaultMaxConsecutiveFailures = 3

    private let keepaliveSeconds: Double
    private let writeTimeoutSeconds: Double
    private let maxConsecutiveFailures: Int

    private var inFlight: [UInt8]?  // 書込み中の物
    private var lastWriteTime = 0.0  // 最後に write を返した時刻
    private var delivered: [UInt8]?  // 最後に送り終えた物
    private var desired: [UInt8]?  // 最後に submit された物
    private var consecutiveFailures = 0
    private var isStalled = false  // stalled を出した後は reset まで何もしない

    public init(keepaliveSeconds: Double, writeTimeoutSeconds: Double, maxConsecutiveFailures: Int) {
        self.keepaliveSeconds = keepaliveSeconds
        self.writeTimeoutSeconds = writeTimeoutSeconds
        self.maxConsecutiveFailures = maxConsecutiveFailures
    }

    // 最新の望みが機器に届いている。
    public var isSettled: Bool {
        inFlight == nil && desired != nil && desired == delivered
    }

    public mutating func submit(_ payload: [UInt8], now: Double) -> GateAction {
        if isStalled { return .none }
        desired = payload
        if inFlight != nil || payload == delivered { return .none }
        return write(payload, now: now)
    }

    public mutating func writeCompleted(now: Double) -> GateAction {
        guard !isStalled, let sent = inFlight else { return .none }
        inFlight = nil
        delivered = sent
        consecutiveFailures = 0
        guard let next = desired, next != sent else { return .none }
        return write(next, now: now)
    }

    public mutating func writeFailed(now: Double) -> GateAction {
        guard !isStalled, inFlight != nil else { return .none }
        inFlight = nil
        delivered = nil
        consecutiveFailures += 1
        if consecutiveFailures >= maxConsecutiveFailures { return stall() }
        guard let next = desired else { return .none }
        return write(next, now: now)
    }

    public mutating func tick(now: Double) -> GateAction {
        if isStalled { return .none }
        let elapsed = now - lastWriteTime
        if inFlight != nil {
            return elapsed >= writeTimeoutSeconds ? stall() : .none
        }
        guard delivered != nil, let next = desired, elapsed >= keepaliveSeconds else { return .none }
        return write(next, now: now)
    }

    public mutating func reset() {
        self = WriteGate(
            keepaliveSeconds: keepaliveSeconds, writeTimeoutSeconds: writeTimeoutSeconds,
            maxConsecutiveFailures: maxConsecutiveFailures)
    }

    private mutating func write(_ payload: [UInt8], now: Double) -> GateAction {
        inFlight = payload
        lastWriteTime = now
        return .write(payload)
    }

    private mutating func stall() -> GateAction {
        isStalled = true
        return .stalled
    }
}
