import Foundation

/// 取り込んだ音と CSV を Documents/Library に置く。可変の状態は持たない。
final class FileLibrary: LibraryPort {
    private let directory: URL

    init(directory: URL = URL.documentsDirectory.appendingPathComponent("Library", isDirectory: true)) {
        self.directory = directory
    }

    func importFile(from url: URL) throws -> String {
        // false は「開始が要らない URL」でも返るので、失敗とはみなさない。
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        // 選んだ物が Library の中の file 自身でも消えないよう、別の場所へ写し切ってから置き換える。
        let manager = FileManager.default
        let staged = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: staged) }
        do {
            try coordinatedCopy(from: url, to: staged)
            // 画面ロック中も読めるようにする。
            try manager.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: staged.path)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)

            let name = url.lastPathComponent
            let destination = self.url(for: name)
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: staged)
            } else {
                try manager.moveItem(at: staged, to: destination)
            }
            return name
        } catch {
            throw AdapterError(code: "IMPORT_FAILED", detail: error.codeLabel)
        }
    }

    func url(for name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    func data(for name: String) throws -> Data {
        let url = self.url(for: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AdapterError(code: "FILE_NOT_FOUND", detail: name)
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw AdapterError(code: "FILE_READ_FAILED", detail: error.codeLabel)
        }
    }

    // iCloud Drive などの、まだ手元に無い file は coordinator が取得を待つ。
    private func coordinatedCopy(from source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readable in
            do {
                try FileManager.default.copyItem(at: readable, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }
}
