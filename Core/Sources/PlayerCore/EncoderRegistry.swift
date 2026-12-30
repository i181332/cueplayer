public struct EncoderRegistry: Sendable {
    public typealias Factory = @Sendable (DeviceProfile) throws -> any CommandEncoder

    private let factories: [String: Factory]

    public init(_ factories: [String: Factory]) {
        self.factories = factories
    }

    public func encoder(for profile: DeviceProfile) throws -> any CommandEncoder {
        guard let factory = factories[profile.encoder] else {
            throw DeviceError.unknownEncoder(profile.encoder)
        }
        return try factory(profile)
    }

    // 新しい系統は、encoder の file を足してここに登録する。
    public static let standard = EncoderRegistry([
        "vorze.rotate.single": { try VorzeSingleRotateEncoder(profile: $0) },
        "vorze.rotate.dual": { try VorzeDualRotateEncoder(profile: $0) },
    ])
}
