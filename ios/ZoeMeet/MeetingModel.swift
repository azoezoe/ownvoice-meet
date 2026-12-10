import SwiftUI
import AVFoundation
import CaptionCore

@MainActor final class MeetingModel: ObservableObject {
    enum Phase { case idle, preparing, listening, finishing }
    @Published private(set) var phase = Phase.idle
    @Published var settings: MobileSettings
    @Published private(set) var captions: [Caption] = []
    @Published private(set) var status = "把手機放在講者附近，按「開始聆聽」。"
    @Published private(set) var level = 0.0
    @Published private(set) var isDemo = false
    @Published var followLatest = true
    private let microphone = Microphone()
    private let client = RealtimeClient()
    private var buffer = CaptionBuffer()
    private var generation = UUID()
    private var startTask: Task<Void, Never>?
    private var pumpTask: Task<Void, Never>?
    private var readTask: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    private var demoTask: Task<Void, Never>?
    private var translations: [String: Task<Void, Never>] = [:]
    private var queue: [String] = []
    private var pendingTurns = 0
    private var key = ""
    private var observers: [NSObjectProtocol] = []
    private static let settingsKey = "zoe-meet-ios-settings-v1"

    init() {
        let saved = UserDefaults.standard.data(forKey: Self.settingsKey)
        var value = saved.flatMap { try? JSONDecoder().decode(MobileSettings.self, from: $0) } ?? MobileSettings()
        value.normalize(); settings = value
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification, AVAudioSession.mediaServicesWereResetNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                if name == AVAudioSession.routeChangeNotification {
                    let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
                    // Setting our own recording category is also a route event, not a device loss.
                    guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue || reason == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue else { return }
                }
                if name == AVAudioSession.interruptionNotification {
                    let type = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
                    guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
                }
                Task { @MainActor in
                    guard let self, self.phase != .idle else { return }
                    self.abort("音訊裝置或通話狀態改變，收音已停止。請確認裝置後重新開始。")
                }
            })
        }
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    func saveSettings(_ value: MobileSettings, newKey: String) throws {
        guard phase == .idle else { throw CaptionFailure.message("請先停止聆聽再修改設定。") }
        if !newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { try KeyStore.save(newKey) }
        var value = value; value.normalize()
        let data = try JSONEncoder().encode(value)
        UserDefaults.standard.set(data, forKey: Self.settingsKey)
        settings = value
    }
    func start() {
        guard phase == .idle else { return }
        resetWork(); isDemo = false; phase = .preparing
        let run = generation
        status = "正在準備麥克風與辨識連線…"
        startTask = Task {
            do {
                key = try KeyStore.read()
                guard await Microphone.requestPermission() else { throw CaptionFailure.message("請到 iPhone「設定 → Zoe Meet」允許麥克風。") }
                try Task.checkCancellation()
                try await client.connect(key: key, spoken: settings.spokenLanguage)
                guard generation == run, !Task.isCancelled else { return }
                let frames = try microphone.start { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.generation == run else { return }
                        self.abort(error.localizedDescription)
                    }
                }
                phase = .listening; status = "聆聽中 · 聲音正在送往 OpenAI"
                UIApplication.shared.isIdleTimerDisabled = true
                readTask = Task {
                    do {
                        while !Task.isCancelled { self.receive(try await client.next(), run: run) }
                    } catch {
                        if generation == run && !Task.isCancelled { abort("辨識連線中斷：\(error.localizedDescription)") }
                    }
                }
                pumpTask = Task {
                    var gate = AudioGate()
                    do {
                        for try await frame in frames {
                            guard generation == run, !Task.isCancelled else { return }
                            level = min(1, AudioGate.rms(frame) * 12)
                            try await send(gate.push(frame))
                        }
                        try await send(gate.finish())
                    } catch {
                        if generation == run && !Task.isCancelled { abort(error.localizedDescription) }
                    }
                }
            } catch {
                if generation == run && !Task.isCancelled { abort(error.localizedDescription) }
            }
        }
    }
    private func send(_ actions: [AudioAction]) async throws {
        for action in actions {
            if action == .commit { pendingTurns += 1 }
            try await client.send(action)
        }
    }
    private func receive(_ event: TranscriptEvent, run: UUID) {
        guard generation == run else { return }
        if case .failure(let message) = event { abort(message); return }
        if let caption = buffer.apply(event) {
            if let i = captions.firstIndex(where: { $0.id == caption.id }) {
                // Preserve translations when a late ASR event arrives.
                captions[i].source = caption.source; captions[i].isFinal = caption.isFinal
            } else {
                var caption = caption; caption.sourceLanguage = settings.spokenLanguage
                captions.append(caption)
            }
            if captions.count > 300 { captions.removeFirst(captions.count - 300) }
            if case .completed = event {
                pendingTurns = max(0, pendingTurns - 1)
                if !caption.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { enqueue(caption.id) }
                else { captions.removeAll { $0.id == caption.id } }
            }
        }
    }
    func stop() {
        if phase == .preparing { abort("已取消，沒有繼續收音。"); return }
        guard phase == .listening else { return }
        microphone.stop(); level = 0; phase = .finishing
        UIApplication.shared.isIdleTimerDisabled = false
        status = "麥克風已停止，正在完成最後一句…"
        let run = generation
        finishTask = Task {
            let deadline = Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled, generation == run, phase == .finishing else { return }
                abort("收音已停止；網路未能完成最後一句。畫面保留已收到的字幕。")
            }
            defer { deadline.cancel() }
            await pumpTask?.value
            for _ in 0..<50 {
                if pendingTurns == 0 || Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard generation == run, !Task.isCancelled else { return }
            let unfinished = pendingTurns > 0
            client.close(); readTask?.cancel(); readTask = nil
            if unfinished { markUnfinished() }
            phase = .idle
            status = unfinished ? "收音已停止；最後一句辨識逾時，畫面保留已收到的原文。" : "已停止收音。字幕保留在畫面，可分享匯出。"
        }
    }
    /// Background, lock, route changes and errors stop capture immediately; no hidden recording.
    func leaveForeground() { if phase != .idle { abort("已離開畫面，收音停止。回來後可重新開始。") } }
    private func abort(_ message: String) {
        generation = UUID(); microphone.stop(); client.close()
        startTask?.cancel(); pumpTask?.cancel(); readTask?.cancel(); finishTask?.cancel()
        translations.values.forEach { $0.cancel() }; translations.removeAll(); queue.removeAll()
        markUnfinished()
        for i in captions.indices where captions[i].isFinal && captions[i].translations.isEmpty { captions[i].error = "翻譯已中止，可點重試。" }
        phase = .idle; level = 0; pendingTurns = 0; key = ""
        UIApplication.shared.isIdleTimerDisabled = false; status = message
    }
    private func resetWork() {
        demoTask?.cancel(); demoTask = nil
        generation = UUID()
        translations.values.forEach { $0.cancel() }; translations.removeAll(); queue.removeAll()
        key = ""; pendingTurns = 0
        for i in captions.indices where captions[i].isFinal && captions[i].translations.isEmpty { captions[i].error = "尚未翻譯，可點重試。" }
        // Keep already completed captions; new server IDs are matched independently.
    }
    func enqueue(_ id: String) {
        guard translations[id] == nil, !queue.contains(id) else { return }
        guard queue.count < 12 else { markError(id, "翻譯排隊過多，請稍後點重試。"); return }
        queue.append(id); drain()
    }
    private func drain() {
        while translations.count < 2 && !queue.isEmpty {
            let id = queue.removeFirst()
            guard let caption = captions.first(where: { $0.id == id }) else { continue }
            let run = generation
            let context = Array(captions.prefix(while: { $0.id != id }).suffix(6).map(\.source))
            let selected = settings.languages; let spoken = caption.sourceLanguage
            translations[id] = Task {
                do {
                    let credential = key.isEmpty ? try KeyStore.read() : key
                    let result = try await TranslationClient().translate(text: caption.source, selected: selected, spoken: spoken, context: context, key: credential)
                    guard generation == run, !Task.isCancelled else { return }
                    if let i = captions.firstIndex(where: { $0.id == id }) { captions[i].translations = result; captions[i].error = nil }
                } catch {
                    if generation == run && !Task.isCancelled { markError(id, error.localizedDescription) }
                }
                if generation == run { translations[id] = nil; drain() }
            }
        }
    }
    private func markError(_ id: String, _ message: String) {
        if let i = captions.firstIndex(where: { $0.id == id }) { captions[i].error = message }
    }
    private func markUnfinished() {
        for i in captions.indices where !captions[i].isFinal {
            captions[i].isFinal = true
            captions[i].error = "這一句辨識未完成，已保留收到的原文。"
        }
    }
    func clear() {
        guard phase == .idle else { return }
        resetWork(); captions.removeAll(); buffer = CaptionBuffer(); isDemo = false
        status = "字幕已清除。"
    }
    func demo() {
        guard phase == .idle else { return }
        clear(); isDemo = true; status = "Demo 示範 · 不收音、不連網、不計費"
        let examples: [[String: String]] = [
            ["en": "Welcome. Today we will discuss the project timeline.", "ja": "ようこそ。本日はプロジェクトのスケジュールについて話し合います。", "zh": "歡迎大家。今天我們要討論專案時程。", "de": "Willkommen. Heute besprechen wir den Projektzeitplan.", "ko": "환영합니다. 오늘은 프로젝트 일정을 논의하겠습니다."],
            ["en": "Could you explain that last point again?", "ja": "最後の点をもう一度説明していただけますか？", "zh": "可以再解釋一次剛才那個重點嗎？", "de": "Könnten Sie den letzten Punkt noch einmal erklären?", "ko": "마지막 요점을 다시 설명해 주시겠어요?"]
        ]
        demoTask = Task {
            for example in examples {
                if Task.isCancelled { return }
                var caption = Caption(id: UUID().uuidString, source: example[settings.spokenLanguage.isEmpty ? "en" : settings.spokenLanguage] ?? example["en"]!)
                caption.sourceLanguage = settings.spokenLanguage.isEmpty ? "en" : settings.spokenLanguage
                caption.translations = example; caption.isFinal = true
                captions.append(caption)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }
    var transcript: String {
        ([isDemo ? "Zoe Meet 示範字幕" : "Zoe Meet 現場字幕"] + captions.flatMap { caption in
            ["原文：\(caption.source)"] + settings.languages.compactMap { language in
                caption.text(for: language, spoken: caption.sourceLanguage).map { "\(language.title)：\($0)" }
            } + [""]
        }).joined(separator: "\n")
    }
}
