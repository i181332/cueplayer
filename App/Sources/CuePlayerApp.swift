import Foundation
import PlayerCore
import SwiftUI

@main
struct CuePlayerApp: App {
    private let model: PlayerViewModel?
    private let startupError: EngineError?

    init() {
        do {
            model = try Self.compose()
            startupError = nil
        } catch {
            model = nil
            startupError = EngineError(error, fallback: "STARTUP_FAILED")
        }
    }

    var body: some Scene {
        WindowGroup {
            if let model {
                RootView(model: model)
            } else if let startupError {
                ErrorBanner(error: startupError)
                    .padding()
            }
        }
    }

    /// 実物を組み立てて動かし始める。Bluetooth の復元で背景から起動された時も動くよう、画面の表示を待たない。
    private static func compose() throws -> PlayerViewModel {
        let catalog = try DeviceCatalog.bundled()
        let log = FileLog()
        let queue = DispatchQueue(
            label: EngineConfig.queueLabel, qos: .userInteractive, attributes: .initiallyInactive)
        let audio = AVAudioAdapter()
        let link = BLEDeviceLink(catalog: catalog, callbackQueue: queue, log: log)
        let engine = PlayerEngine(
            queue: queue, audio: audio, link: link, clock: SystemClock(), logger: log,
            settingsStore: JSONSettingsStore(log: log), library: FileLibrary(), catalog: catalog)

        engine.rememberDevice = { id, name in
            link.remember(id: id, name: name)
        }
        audio.onRemoteCommand = { [weak engine] shouldPlay in
            if shouldPlay {
                engine?.play()
            } else {
                engine?.pause()
            }
        }
        let model = PlayerViewModel(engine: engine)
        engine.start()
        return model
    }
}
