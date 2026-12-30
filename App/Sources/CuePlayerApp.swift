import SwiftUI

@main
struct CuePlayerApp: App {
    private let launchLogError: String?

    init() {
        do {
            try Self.appendLaunchLog()
            launchLogError = nil
        } catch {
            launchLogError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(launchLogError: launchLogError)
        }
    }

    /// Documents/logs/launch.log に起動日時を1行足す（「ファイル」アプリから見える）。
    private static func appendLaunchLog() throws {
        let files = FileManager.default
        let documents = try files.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = documents.appendingPathComponent("logs", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        let line = Data((formatter.string(from: Date()) + "\n").utf8)

        let log = directory.appendingPathComponent("launch.log")
        if files.fileExists(atPath: log.path) {
            let handle = try FileHandle(forWritingTo: log)
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
            try handle.close()
        } else {
            try line.write(to: log)
        }
    }
}
