// 回転の 1 byte。上位 bit が向き、下位が速さ（0...99）。停止は向きに関係なく 0x80。
private func rotationByte(_ command: ActuatorCommand) -> UInt8 {
    switch command {
    case let .rotate(speed, clockwise):
        let value = UInt8(min(max(speed, 0), 99))
        if value == 0 { return 0x80 }
        return (clockwise ? 0x80 : 0) | value
    }
}

private func deviceByte(of profile: DeviceProfile) throws -> UInt8 {
    let key = "deviceByte"
    guard let value = profile.params[key] else { throw DeviceError.missingParam(key) }
    guard let byte = UInt8(exactly: value) else { throw DeviceError.invalidCatalog }
    return byte
}

private func requireChannels(_ expected: Int, _ commands: [ActuatorCommand]) throws {
    guard commands.count == expected else {
        throw DeviceError.channelMismatch(expected: expected, found: commands.count)
    }
}

// [deviceByte, 0x01, d]
struct VorzeSingleRotateEncoder: CommandEncoder {
    private let device: UInt8

    init(profile: DeviceProfile) throws {
        device = try deviceByte(of: profile)
    }

    func encode(_ commands: [ActuatorCommand]) throws -> [UInt8] {
        try requireChannels(1, commands)
        return [device, 0x01, rotationByte(commands[0])]
    }
}

// [deviceByte, dL, dR]
struct VorzeDualRotateEncoder: CommandEncoder {
    private let device: UInt8

    init(profile: DeviceProfile) throws {
        device = try deviceByte(of: profile)
    }

    func encode(_ commands: [ActuatorCommand]) throws -> [UInt8] {
        try requireChannels(2, commands)
        return [device, rotationByte(commands[0]), rotationByte(commands[1])]
    }
}
