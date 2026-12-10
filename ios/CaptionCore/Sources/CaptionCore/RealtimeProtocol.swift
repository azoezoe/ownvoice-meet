import Foundation

public enum TranscriptEvent: Equatable {
    case ready
    case committed(String)
    case delta(String, String)
    case completed(String, String)
    case failure(String)
    case ignored
}

public enum RealtimeProtocol {
    public static let sampleRate = 24_000
    public static let frameBytes = 4_800 // 100 ms, PCM16 mono
    public static let endpoint = URL(string: "wss://api.openai.com/v1/realtime?intent=transcription")!

    public static func sessionUpdate(spoken: String) -> [String: Any] {
        var transcription: [String: Any] = ["model": "gpt-live-transcribe", "delay": "low"]
        if !spoken.isEmpty { transcription["languages"] = [spoken] }
        return ["type": "session.update", "session": [
            "type": "transcription", "audio": ["input": [
                "format": ["type": "audio/pcm", "rate": sampleRate],
                "transcription": transcription, "turn_detection": NSNull()
            ]]
        ]]
    }
    public static func parse(_ data: Data) throws -> TranscriptEvent {
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let id = json["item_id"] as? String ?? ""
        switch json["type"] as? String {
        case "session.updated": return .ready
        case "input_audio_buffer.committed": return id.isEmpty ? .ignored : .committed(id)
        case "conversation.item.input_audio_transcription.delta":
            return id.isEmpty ? .ignored : .delta(id, json["delta"] as? String ?? "")
        case "conversation.item.input_audio_transcription.completed":
            return id.isEmpty ? .ignored : .completed(id, json["transcript"] as? String ?? "")
        case "conversation.item.input_audio_transcription.failed", "error":
            let error = json["error"] as? [String: Any]
            return .failure(error?["message"] as? String ?? "語音辨識失敗，請停止後重新開始。")
        default: return .ignored
        }
    }
}

/// Preserve server item identity: different utterances may finish out of order.
public struct CaptionBuffer {
    public private(set) var captions: [Caption] = []
    public let limit: Int
    public init(limit: Int = 300) { self.limit = max(1, limit) }
    @discardableResult public mutating func apply(_ event: TranscriptEvent) -> Caption? {
        let id: String
        switch event {
        case .committed(let value), .delta(let value, _), .completed(let value, _): id = value
        default: return nil
        }
        if !captions.contains(where: { $0.id == id }) { captions.append(Caption(id: id)) }
        guard let i = captions.firstIndex(where: { $0.id == id }) else { return nil }
        switch event {
        case .delta(_, let text):
            if !captions[i].isFinal { captions[i].source += text }
        case .completed(_, let text): captions[i].source = text; captions[i].isFinal = true
        default: break
        }
        let result = captions[i]
        if captions.count > limit { captions.removeFirst(captions.count - limit) }
        return result
    }
}
