import Foundation

public struct DeviceCatalog: Equatable, Sendable {
    public var profiles: [DeviceProfile]

    public init(profiles: [DeviceProfile]) {
        self.profiles = profiles
    }

    // 全件を検査し、1 件でも誤りがあれば invalidCatalog。
    public init(json: Data, encoders: EncoderRegistry = .standard) throws {
        do {
            let decoded = try JSONDecoder().decode([DeviceProfile].self, from: json)
            try Self.validate(decoded, encoders: encoders)
            profiles = decoded
        } catch {
            throw DeviceError.invalidCatalog
        }
    }

    // 誤った定義を残すと、送る時に毎回失敗して停止も送れない。
    private static func validate(_ profiles: [DeviceProfile], encoders: EncoderRegistry) throws {
        var ids: Set<String> = []
        for profile in profiles {
            let encoder = try encoders.encoder(for: profile)
            guard profile.channelCount == encoder.channelCount,
                  profile.keepaliveSeconds > 0,
                  !profile.advertisedNames.isEmpty,
                  ids.insert(profile.id).inserted
            else { throw DeviceError.invalidCatalog }
        }
    }

    // 同梱の Resources/devices.json。
    public static func bundled() throws -> DeviceCatalog {
        guard let url = Bundle.module.url(forResource: "devices", withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else { throw DeviceError.invalidCatalog }
        return try DeviceCatalog(json: data)
    }

    public func profile(advertisedName: String) -> DeviceProfile? {
        // String の == は正規等価も一致とするため、「完全一致」は byte 列で比べる。
        profiles.first { $0.advertisedNames.contains { $0.utf8.elementsEqual(advertisedName.utf8) } }
    }

    public func profile(id: String) -> DeviceProfile? {
        profiles.first { $0.id == id }
    }
}
