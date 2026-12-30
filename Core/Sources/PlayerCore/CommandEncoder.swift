// 命令の列を、機器へ書き込む byte 列にする。
public protocol CommandEncoder: Sendable {
    func encode(_ commands: [ActuatorCommand]) throws -> [UInt8]
}
