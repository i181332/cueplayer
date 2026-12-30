import SwiftUI

// 直近の記録。
struct LogSection: View {
    let lines: [String]

    var body: some View {
        GroupBox("記録") {
            Text(lines.joined(separator: "\n"))
                .font(.system(size: 10, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
