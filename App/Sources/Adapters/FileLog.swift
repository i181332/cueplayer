import Foundation

/// Documents/logs/yyyyMMdd.log に1行ずつ追記する。状態は queue の上だけで触る。
final class FileLog: LogPort {
    private static let retainedLineCount = 200

    private let queue = DispatchQueue(label: "com.hhll.cueplayer.log")
    private let directory: URL
    private let dayFormatter: DateFormatter
    private let timeFormatter: ISO8601DateFormatter

    private var lines: [String] = []
    private var handle: FileHandle?
    private var openDay: String?
    private var isFailing = false

    init(directory: URL = URL.documentsDirectory.appendingPathComponent("logs", isDirectory: true)) {
        self.directory = directory
        dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")  // 和暦などの設定に左右されない
        dayFormatter.dateFormat = "yyyyMMdd"
        timeFormatter = ISO8601DateFormatter()
        timeFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        timeFormatter.timeZone = .current
    }

    func log(_ code: String, _ message: String) {
        let date = Date()
        queue.async { self.append(code, message, at: date) }
    }

    func recent(_ n: Int) -> [String] {
        queue.sync { Array(lines.suffix(max(0, n))) }
    }

    // MARK: queue の上

    private func append(_ code: String, _ message: String, at date: Date) {
        let line = format(code, message, at: date)
        remember(line)
        do {
            let handle = try openHandle(for: dayFormatter.string(from: date))
            try handle.write(contentsOf: Data((line + "\n").utf8))
            isFailing = false
        } catch {
            try? handle?.close()
            handle = nil
            // 書けない間ずっと足すと、残したい行が押し出される。書けなくなった時に1回だけ残す。
            if !isFailing {
                isFailing = true
                remember(format("LOG_WRITE_FAILED", error.codeLabel, at: date))
            }
        }
    }

    private func format(_ code: String, _ message: String, at date: Date) -> String {
        let oneLine = message.components(separatedBy: .newlines).joined(separator: " ")
        return "\(timeFormatter.string(from: date)) \(code) \(oneLine)"
    }

    private func remember(_ line: String) {
        lines.append(line)
        if lines.count > Self.retainedLineCount {
            lines.removeFirst(lines.count - Self.retainedLineCount)
        }
    }

    private func openHandle(for day: String) throws -> FileHandle {
        if let handle, openDay == day { return handle }
        try? handle?.close()
        handle = nil

        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(day).log")
        if !manager.fileExists(atPath: url.path) {
            // 画面ロック中も書けるようにする。失敗は次の FileHandle が投げる。
            _ = manager.createFile(
                atPath: url.path, contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        let opened = try FileHandle(forWritingTo: url)
        try opened.seekToEnd()
        handle = opened
        openDay = day
        return opened
    }
}
