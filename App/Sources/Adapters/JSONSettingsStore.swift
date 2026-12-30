import Foundation

/// Documents/settings.json。読み書きは queue の上で1つずつ行う。
final class JSONSettingsStore: SettingsPort {
    private let queue = DispatchQueue(label: "com.hhll.cueplayer.settings")
    private let url: URL
    private let brokenURL: URL
    private let log: LogPort

    init(directory: URL = .documentsDirectory, log: LogPort) {
        url = directory.appendingPathComponent("settings.json")
        brokenURL = directory.appendingPathComponent("settings.broken.json")
        self.log = log
    }

    func load() -> AppSettings {
        queue.sync {
            guard FileManager.default.fileExists(atPath: url.path) else { return AppSettings() }
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                log.log("SETTINGS_READ_FAILED", error.codeLabel)
                return AppSettings()
            }
            do {
                return try JSONDecoder().decode(AppSettings.self, from: data)
            } catch {
                log.log("SETTINGS_BROKEN", error.codeLabel)
                setAsideBrokenFile()
                return AppSettings()
            }
        }
    }

    func save(_ settings: AppSettings) throws {
        try queue.sync {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(settings)
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                throw AdapterError(code: "SETTINGS_SAVE_FAILED", detail: error.codeLabel)
            }
        }
    }

    private func setAsideBrokenFile() {
        let manager = FileManager.default
        do {
            if manager.fileExists(atPath: brokenURL.path) {
                try manager.removeItem(at: brokenURL)
            }
            try manager.moveItem(at: url, to: brokenURL)
        } catch {
            log.log("SETTINGS_BACKUP_FAILED", error.codeLabel)
        }
    }
}
