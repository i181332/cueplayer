import Foundation
import UIKit

// アプリの状態の変化。
extension PlayerEngine {
    func observeAppLifecycle() {
        // queue を nil にすると、通知を出した thread（main）でそのまま呼ばれる。
        observe(UIApplication.willEnterForegroundNotification) { engine in
            engine.queue.async { engine.resetSessions() }
        }
        observe(UIApplication.didEnterBackgroundNotification) { engine in
            engine.stopScan()
        }
        observe(UIApplication.willTerminateNotification) { engine in
            engine.shutdownAndWait()
        }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping (PlayerEngine) -> Void) {
        let observer = NotificationCenter.default.addObserver(
            forName: name, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            action(self)
        }
        lifecycleObservers.append(observer)
    }

    /// 全機器に停止を届けてから切る。戻るとアプリが終わるので、呼んだ thread（main）を待たせる
    private func shutdownAndWait() {
        let done = DispatchSemaphore(value: 0)
        queue.async {
            self.logger.log("APP_TERMINATE", "")
            for slot in Array(self.slots.values) {
                self.beginDisconnect(slot)
            }
            // 全機器を切り始めてから置く。先に置くと、1台目が切れた時点で終わったことになる。
            self.shutdownCompletion = { done.signal() }
            self.completeShutdownIfDone()
        }
        let limit = EngineConfig.settleTimeoutSeconds + EngineConfig.shutdownMarginSeconds
        _ = done.wait(timeout: .now() + limit)
    }

    func completeShutdownIfDone() {
        guard let completion = shutdownCompletion,
              !slots.values.contains(where: { $0.status == .disconnecting })
        else { return }
        shutdownCompletion = nil
        completion()
    }
}
