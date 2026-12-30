public struct DeviceProfile: Codable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let advertisedNames: [String]  // 完全一致
    public let serviceUUID: String
    public let writeCharacteristicUUID: String
    public let channelCount: Int
    public let encoder: String
    public let params: [String: Int]
    public let keepaliveSeconds: Double

    public init(
        id: String, displayName: String, advertisedNames: [String], serviceUUID: String,
        writeCharacteristicUUID: String, channelCount: Int, encoder: String, params: [String: Int],
        keepaliveSeconds: Double
    ) {
        self.id = id
        self.displayName = displayName
        self.advertisedNames = advertisedNames
        self.serviceUUID = serviceUUID
        self.writeCharacteristicUUID = writeCharacteristicUUID
        self.channelCount = channelCount
        self.encoder = encoder
        self.params = params
        self.keepaliveSeconds = keepaliveSeconds
    }
}
