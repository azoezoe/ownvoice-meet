import AVFoundation
import CaptionCore

final class Microphone {
    private let engine = AVAudioEngine()
    private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
    private var installed = false
    private var frames = PCMFrameBuffer()
    private var failed = false
    private let lock = NSLock()

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
        }
    }
    func start(onFailure: @escaping (Error) -> Void) throws -> AsyncThrowingStream<Data, Error> {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: [.allowBluetooth])
        try audio.setPreferredSampleRate(24_000)
        try audio.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: output) else {
            stop(); throw CaptionFailure.message("無法開啟麥克風，請檢查輸入裝置後重試。")
        }
        frames = PCMFrameBuffer(); failed = false
        let stream = AsyncThrowingStream<Data, Error>(bufferingPolicy: .bufferingOldest(20)) { self.continuation = $0 }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            guard !self.failed else { return }
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 24_000 / format.sampleRate) + 32)
            guard let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: pcm, error: &error) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true; status.pointee = .haveData; return buffer
            }
            if let error {
                self.failed = true; self.continuation?.finish(throwing: error); onFailure(error); return
            }
            guard let samples = pcm.int16ChannelData?[0], pcm.frameLength > 0 else { return }
            let bytes = Data(bytes: samples, count: Int(pcm.frameLength) * 2)
            for frame in self.frames.append(bytes) {
                if case .dropped? = self.continuation?.yield(frame) {
                    let error = CaptionFailure.message("網路傳送跟不上收音，已停止。請改善連線後重新開始。")
                    self.failed = true; self.continuation?.finish(throwing: error); onFailure(error)
                    return
                }
            }
        }
        installed = true
        do { engine.prepare(); try engine.start() } catch { stop(); throw error }
        return stream
    }
    func stop() {
        if installed { engine.inputNode.removeTap(onBus: 0); installed = false }
        engine.stop()
        lock.lock()
        if let final = frames.finish() { continuation?.yield(final) }
        continuation?.finish(); continuation = nil
        lock.unlock()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
