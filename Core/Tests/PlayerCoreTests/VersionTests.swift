import PlayerCore
import XCTest

// 仮置き。本物の試験ができたら置き換える。
final class VersionTests: XCTestCase {
    func testVersionIsNotEmpty() {
        XCTAssertFalse(PlayerCore.version.isEmpty)
    }
}
