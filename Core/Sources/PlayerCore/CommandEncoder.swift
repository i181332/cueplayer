// 命令の列を、機器へ書き込む byte 列にする。
public protocol CommandEncoder: Sendable {
    var channelCount: Int { get }
    var idleCommand: ActuatorCommand { get }  // この系統の「止まっている」命令
    // 扱えない種類の命令は unsupportedCommand。
    func encode(_ commands: [ActuatorCommand]) throws -> [UInt8]
}
