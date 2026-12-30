public enum GateAction: Equatable, Sendable {
    case none
    case write([UInt8])
    case stalled
}

// 機器 1 台につき 1 つ。書込みは溜めず、最新の値を 1 つだけ持つ。時刻は呼ぶ側が渡す。
public struct WriteGate: Equatable, Sendable {
    public static let defaultKeepaliveSeconds = 5.0
    public static let defaultWriteTimeoutSeconds = 2.0

    private let keepaliveSeconds: Double
    private let writeTimeoutSeconds: Double

    private var lastSent: [UInt8]?
    private var lastWriteTime = 0.0
    private var isWriting = false
    private var isStalled = false
    private var pending: [UInt8]?

    public init(keepaliveSeconds: Double, writeTimeoutSeconds: Double) {
        self.keepaliveSeconds = keepaliveSeconds
        self.writeTimeoutSeconds = writeTimeoutSeconds
    }

    public mutating func submit(_ payload: [UInt8], now: Double) -> GateAction {
        if isWriting {
            pending = payload
            return .none
        }
        if payload == lastSent { return .none }
        return write(payload, now: now)
    }

    public mutating func writeCompleted(now: Double) -> GateAction {
        // stalled の後は reset まで書込み中のまま。
        guard isWriting, !isStalled else { return .none }
        isWriting = false
        let remembered = pending
        pending = nil
        guard let next = remembered, next != lastSent else { return .none }
        return write(next, now: now)
    }

    public mutating func tick(now: Double) -> GateAction {
        guard let lastSent else { return .none }
        let elapsed = now - lastWriteTime
        if isWriting {
            if isStalled || elapsed < writeTimeoutSeconds { return .none }
            isStalled = true
            return .stalled
        }
        return elapsed >= keepaliveSeconds ? write(lastSent, now: now) : .none
    }

    public mutating func reset() {
        self = WriteGate(keepaliveSeconds: keepaliveSeconds, writeTimeoutSeconds: writeTimeoutSeconds)
    }

    private mutating func write(_ payload: [UInt8], now: Double) -> GateAction {
        lastSent = payload
        lastWriteTime = now
        isWriting = true
        return .write(payload)
    }
}
