import Foundation
import PlayerCore
import XCTest

// Fixtures の CSV を読む。
func fixture(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> Data {
    let url = try XCTUnwrap(
        Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures"),
        "fixture がない: \(name).csv", file: file, line: line)
    return try Data(contentsOf: url)
}

// 改行を CRLF にする。.gitattributes が eol=lf のため、CRLF の file は commit できないので試験内で作る。
func crlf(_ data: Data) -> Data {
    var bytes: [UInt8] = []
    for byte in data {
        if byte == 0x0A { bytes.append(0x0D) }
        bytes.append(byte)
    }
    return Data(bytes)
}

func csv(_ text: String) -> Data { Data(text.utf8) }

func rotate(_ speed: Int, _ clockwise: Bool) -> ActuatorCommand {
    .rotate(speed: speed, clockwise: clockwise)
}
