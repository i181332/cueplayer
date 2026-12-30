import Foundation
import PlayerCore

// 音と台本: 再生の操作・取り込み・音の event。
extension PlayerEngine {
    // MARK: 操作（どの thread からでも呼べる）

    func play() {
        queue.async {
            guard self.audioName != nil else {
                self.fail(EngineError(code: "AUDIO_NOT_SELECTED", message: "音が選ばれていません"))
                return
            }
            self.wantsPlayback = true
            self.isInterrupted = false
            self.onMain { self.audio.play() }
        }
    }

    func pause() {
        queue.async {
            self.wantsPlayback = false
            self.onMain { self.audio.pause() }
        }
    }

    func seek(to seconds: Double) {
        onMain { self.audio.seek(to: seconds) }
    }

    func setLoops(_ loops: Bool) {
        queue.async {
            self.updateSettings { $0.loops = loops }
            self.onMain { self.audio.loops = loops }
        }
    }

    /// 今の出力先の調整値。ドラッグの途中は save を false にして、値だけを反映する
    func setUserOffset(_ seconds: Double, save: Bool) {
        queue.async {
            let range = EngineConfig.userOffsetRange
            let value = min(max(seconds, range.lowerBound), range.upperBound)
            self.userOffset = value
            guard save else { return }
            let route = self.routeName
            self.updateSettings { $0.routeOffsets[route] = value }
        }
    }

    func importAudio(_ url: URL) {
        importFile(url) { name in
            self.queue.async { self.openAudio(name) }
        }
    }

    func importScript(_ url: URL) {
        importFile(url) { name in
            let report = try self.readScript(name)
            self.queue.async {
                self.useScript(report, name: name)
                self.updateSettings { $0.scriptFile = name }
            }
        }
    }

    // MARK: 取り込み

    /// 大きい file の写しで周回を止めないよう、周回とは別の queue で行う
    private func importFile(_ url: URL, then use: @escaping (String) throws -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            do {
                try use(self.library.importFile(from: url))
            } catch {
                let failure = EngineError(error, fallback: "IMPORT_FAILED")
                self.queue.async { self.fail(failure) }
            }
        }
    }

    private func readScript(_ name: String) throws -> ParseReport {
        try ScriptParser.parse(library.data(for: name), formatID: nil)
    }

    private func useScript(_ report: ParseReport, name: String) {
        self.report = report
        scriptName = name
        for slot in slots.values {
            slot.session?.script = report.script
        }
        logger.log("SCRIPT_LOADED", "\(report.script.formatID) skipped=\(report.skippedLines.count)")
    }

    private func openAudio(_ name: String) {
        wantsPlayback = false
        let url = library.url(for: name)
        let loops = settings.loops
        onMain {
            do {
                try self.audio.load(url: url)
                self.audio.loops = loops
                self.queue.async {
                    self.audioName = name
                    self.updateSettings { $0.audioFile = name }
                }
            } catch {
                let failure = EngineError(error, fallback: "AUDIO_LOAD_FAILED")
                self.queue.async { self.fail(failure) }
            }
        }
    }

    // MARK: 起動時

    func restoreMedia() {
        useRoute(audio.routeName)
        if let name = settings.audioFile { openAudio(name) }
        if let name = settings.scriptFile {
            do {
                useScript(try readScript(name), name: name)
            } catch {
                fail(EngineError(error, fallback: "SCRIPT_LOAD_FAILED"))
            }
        }
    }

    // MARK: event

    func handleAudioEvent(_ event: AudioEvent) {
        switch event {
        case .interruptionBegan:
            isInterrupted = true
            logger.log("INTERRUPTION_BEGAN", "")
        case .interruptionEnded(let shouldResume):
            isInterrupted = false
            logger.log("INTERRUPTION_ENDED", "shouldResume=\(shouldResume)")
            // 再開しないと決まったら、次の中断の終わりにも鳴り出さないようにする。
            wantsPlayback = wantsPlayback && shouldResume
            if wantsPlayback {
                onMain { self.audio.play() }
            }
        case .routeChanged(let name):
            logger.log("ROUTE_CHANGED", name)
            useRoute(name)
            forgetPlaybackIfPaused()
        case .finished:
            wantsPlayback = false
            onMain {
                self.audio.pause()
                self.audio.seek(to: 0)
            }
        case .failed(let message):
            wantsPlayback = false
            fail(EngineError(code: "AUDIO_FAILED", message: message))
        }
    }

    private func useRoute(_ name: String) {
        routeName = name
        userOffset = settings.routeOffsets[name] ?? 0
    }

    /// イヤホンが抜けて止まった後に、着信の終わりなどでスピーカーから鳴り出さないようにする
    private func forgetPlaybackIfPaused() {
        onMain {
            let isAdvancing = self.audio.isAdvancing
            self.queue.async {
                if !isAdvancing && !self.isInterrupted { self.wantsPlayback = false }
            }
        }
    }

    private func onMain(_ work: @escaping () -> Void) {
        DispatchQueue.main.async(execute: work)
    }
}
