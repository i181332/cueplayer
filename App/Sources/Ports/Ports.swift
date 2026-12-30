import Foundation

// 外とのつなぎの型。実物は Adapters、使う側は Engine。判断はここに書かない。
// 仕様: docs/spec-app-prototype.md §3

// MARK: 音

enum AudioEvent {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case routeChanged(String)
    case finished
    case failed(String)
}

protocol AudioPort: AnyObject {
    func load(url: URL) throws
    func play()
    func pause()
    func seek(to seconds: Double)
    var currentTime: Double { get }
    var duration: Double { get }
    /// 再生中で、中断されていない（音が実際に進んでいる）
    var isAdvancing: Bool { get }
    var outputLatency: Double { get }
    /// 出力先の名前。出力先ごとの調整値の鍵にする
    var routeName: String { get }
    /// 1曲ループ
    var loops: Bool { get set }
    var onEvent: ((AudioEvent) -> Void)? { get set }
}

// MARK: 機器

enum DeviceLinkEvent {
    case bluetoothState(String)
    case discovered(id: UUID, name: String)
    case ready(id: UUID, name: String)
    case disconnected(id: UUID, reason: String?)
    case writeCompleted(id: UUID)
    case writeFailed(id: UUID, reason: String)
}

protocol DeviceLinkPort: AnyObject {
    func startScan()
    func stopScan()
    /// 期限なしでつなぐ。切れたら実物が同じ識別子へつなぎ直す
    func connect(_ id: UUID)
    /// 自分から切る。以後はつなぎ直さない
    func disconnect(_ id: UUID)
    func write(_ bytes: [UInt8], to id: UUID, withResponse: Bool)
    /// event は Engine の queue の上で呼ぶ（実物の init で queue を受け取る）
    var onEvent: ((DeviceLinkEvent) -> Void)? { get set }
}

// MARK: 時計・記録

protocol ClockPort {
    /// 単調に増える秒
    var now: Double { get }
}

protocol LogPort: AnyObject {
    func log(_ code: String, _ message: String)
    /// 直近の n 行（新しい順ではなく、書いた順）
    func recent(_ n: Int) -> [String]
}

// MARK: 設定・取り込んだ file

struct KnownDevice: Codable, Equatable {
    var id: UUID
    var profileID: String
    var name: String
}

struct AppSettings: Codable, Equatable {
    var audioFile: String? = nil
    var scriptFile: String? = nil
    var swap: Bool = false
    var loops: Bool = false
    /// 出力先の名前 → 調整値（秒。-0.5...0.5）
    var routeOffsets: [String: Double] = [:]
    var knownDevices: [KnownDevice] = []
}

protocol SettingsPort: AnyObject {
    /// 無い・壊れている時は既定値を返し、壊れていた事は記録に残す
    func load() -> AppSettings
    func save(_ settings: AppSettings) throws
}

protocol LibraryPort: AnyObject {
    /// 「ファイル」から選んだ物を Documents/Library に写し、その名前を返す
    func importFile(from url: URL) throws -> String
    func url(for name: String) -> URL
    func data(for name: String) throws -> Data
}
