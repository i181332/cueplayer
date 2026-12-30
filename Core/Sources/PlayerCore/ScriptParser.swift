import Foundation

public struct ParseReport: Equatable, Sendable {
    public let script: Script
    public let skippedLines: [Int]  // 1 始まりの行番号
    public let detected: Bool

    public init(script: Script, skippedLines: [Int], detected: Bool) {
        self.script = script
        self.skippedLines = skippedLines
        self.detected = detected
    }
}

public enum ScriptParser {
    // 最初の列が時刻として読めた行。
    private struct DataLine {
        let number: Int
        let time: Double
        let columns: [String]
    }

    public static func parse(
        _ data: Data, formatID: String?, registry: ScriptFormatRegistry = .standard
    ) throws -> ParseReport {
        let (lines, unreadable) = read(data)
        var skipped = unreadable
        guard let first = lines.first else { throw ScriptError.emptyScript }
        // 基準の行: 列数がどれかの形式に合う最初のデータ行。無ければ最初のデータ行。
        let reference = lines.first { registry.detect(columnCount: $0.columns.count) != nil } ?? first
        let format = try resolveFormat(id: formatID, columnCount: reference.columns.count, in: registry)

        var rows: [(line: Int, row: ScriptRow)] = []
        for line in lines {
            let values = line.columns.dropFirst().compactMap { Double($0) }
            guard line.columns.count == format.columnCount, values.count == line.columns.count - 1,
                  let commands = format.decode(values)
            else {
                skipped.append(line.number)
                continue
            }
            rows.append((line.number, ScriptRow(time: line.time * format.timeUnit, commands: commands)))
        }
        guard !rows.isEmpty else { throw ScriptError.emptyScript }

        // 標準の sort は安定を保証しないので、同じ時刻は行番号で順を決める。
        rows.sort { ($0.row.time, $0.line) < ($1.row.time, $1.line) }
        let script = Script(formatID: format.id, channelCount: format.channelCount, rows: rows.map { $0.row })
        return ParseReport(script: script, skippedLines: skipped.sorted(), detected: formatID == nil)
    }

    // byte のまま LF で分ける（String では CRLF が 1 文字になり分けられない）。CR は空白として除く。
    private static func read(_ data: Data) -> (lines: [DataLine], skipped: [Int]) {
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }

        var lines: [DataLine] = []
        var skipped: [Int] = []
        for (index, raw) in bytes.split(separator: 0x0A, omittingEmptySubsequences: false).enumerated() {
            let text = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            let columns = text.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let time = Double(columns[0]), time.isFinite, time >= 0 else {
                skipped.append(index + 1)
                continue
            }
            lines.append(DataLine(number: index + 1, time: time, columns: columns))
        }
        return (lines, skipped)
    }

    private static func resolveFormat(
        id: String?, columnCount: Int, in registry: ScriptFormatRegistry
    ) throws -> ScriptFormat {
        guard let id else {
            guard let format = registry.detect(columnCount: columnCount) else {
                throw ScriptError.undetectable(columnCount: columnCount)
            }
            return format
        }
        guard let format = registry.format(id: id) else { throw ScriptError.unknownFormat }
        guard format.columnCount == columnCount else {
            throw ScriptError.columnMismatch(expected: format.columnCount, found: columnCount)
        }
        return format
    }
}
