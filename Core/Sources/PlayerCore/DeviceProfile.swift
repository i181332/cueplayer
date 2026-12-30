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
    public let writeWithResponse: Bool  // json に無ければ true

    public init(
        id: String, displayName: String, advertisedNames: [String], serviceUUID: String,
        writeCharacteristicUUID: String, channelCount: Int, encoder: String, params: [String: Int],
        keepaliveSeconds: Double, writeWithResponse: Bool = true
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
        self.writeWithResponse = writeWithResponse
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, advertisedNames, serviceUUID, writeCharacteristicUUID
        case channelCount, encoder, params, keepaliveSeconds, writeWithResponse
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        advertisedNames = try values.decode([String].self, forKey: .advertisedNames)
        serviceUUID = try values.decode(String.self, forKey: .serviceUUID)
        writeCharacteristicUUID = try values.decode(String.self, forKey: .writeCharacteristicUUID)
        channelCount = try values.decode(Int.self, forKey: .channelCount)
        encoder = try values.decode(String.self, forKey: .encoder)
        params = try values.decode([String: Int].self, forKey: .params)
        keepaliveSeconds = try values.decode(Double.self, forKey: .keepaliveSeconds)
        writeWithResponse = try values.decodeIfPresent(Bool.self, forKey: .writeWithResponse) ?? true
    }
}
