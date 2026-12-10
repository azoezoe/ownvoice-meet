import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// BYOK personal app: credentials stay in the app's Keychain and are sent only to OpenAI.
@MainActor public final class RealtimeClient {
    private var socket: URLSessionWebSocketTask?
    private let session = URLSession(configuration: .ephemeral)
    public init() {}
    public func connect(key: String, spoken: String) async throws {
        var request = URLRequest(url: RealtimeProtocol.endpoint)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let ws = session.webSocketTask(with: request)
        socket = ws; ws.resume()
        // Cancel the underlying socket on timeout: cancelling a receiving Task alone is not enough.
        let deadline = Task {
            try await Task.sleep(nanoseconds: 12_000_000_000)
            ws.cancel(with: .goingAway, reason: nil)
        }
        defer { deadline.cancel() }
        do {
            try await send(RealtimeProtocol.sessionUpdate(spoken: spoken))
            while true {
                let event = try await next()
                if event == .ready { return }
                if case .failure(let message) = event { throw CaptionFailure.message(message) }
            }
        } catch { close(); throw error }
    }
    public func next() async throws -> TranscriptEvent {
        guard let socket else { throw CaptionFailure.message("辨識連線已關閉。") }
        switch try await socket.receive() {
        case .string(let text): return try RealtimeProtocol.parse(Data(text.utf8))
        case .data(let bytes): return try RealtimeProtocol.parse(bytes)
        @unknown default: return .ignored
        }
    }
    public func send(_ action: AudioAction) async throws {
        switch action {
        case .append(let bytes): try await send(["type": "input_audio_buffer.append", "audio": bytes.base64EncodedString()])
        case .commit: try await send(["type": "input_audio_buffer.commit"])
        case .clear: try await send(["type": "input_audio_buffer.clear"])
        }
    }
    private func send(_ object: [String: Any]) async throws {
        guard let socket else { throw CaptionFailure.message("辨識連線已關閉。") }
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
    public func close() { socket?.cancel(with: .normalClosure, reason: nil); socket = nil }
}
