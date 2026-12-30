import Foundation

public struct DeviceCatalog: Equatable, Sendable {
    public var profiles: [DeviceProfile]

    public init(profiles: [DeviceProfile]) {
        self.profiles = profiles
    }

    public init(json: Data) throws {
        do {
            profiles = try JSONDecoder().decode([DeviceProfile].self, from: json)
        } catch {
            throw DeviceError.invalidCatalog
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
