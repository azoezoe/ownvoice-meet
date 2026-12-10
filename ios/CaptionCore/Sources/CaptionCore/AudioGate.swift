import Foundation

public enum AudioAction: Equatable { case append(Data), commit, clear }

/// 100 ms PCM frames. Keep 300 ms before speech, finish after 700 ms silence or 6 s,
/// and commit the last spoken fragment when Stop is pressed. No silence-only commits.
public struct AudioGate {
    private var preroll: [Data] = []
    private var active = false
    private var voiced = 0
    private var quiet = 0
    private var frames = 0
    public init() {}
    public static func rms(_ pcm: Data) -> Double {
        guard pcm.count >= 2 else { return 0 }
        let bytes = [UInt8](pcm)
        var sum = 0.0
        for i in stride(from: 0, to: bytes.count - 1, by: 2) {
            let value = Double(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)) / 32768
            sum += value * value
        }
        return (sum / Double(bytes.count / 2)).squareRoot()
    }
    public mutating func push(_ pcm: Data) -> [AudioAction] {
        let loud = Self.rms(pcm) > 0.008
        if !active && !loud {
            preroll.append(pcm)
            if preroll.count > 3 { preroll.removeFirst() }
            return []
        }
        var actions: [AudioAction] = []
        if !active {
            active = true; voiced = 0; quiet = 0; frames = 0
            actions += preroll.map(AudioAction.append); preroll.removeAll()
        }
        actions.append(.append(pcm))
        frames += 1
        if loud { voiced += 1; quiet = 0 } else { quiet += 1 }
        if quiet >= 7 || frames >= 60 { actions += finish() }
        return actions
    }
    public mutating func finish() -> [AudioAction] {
        guard active else { return [] }
        active = false; preroll.removeAll()
        return [voiced >= 3 ? .commit : .clear]
    }
}

public struct PCMFrameBuffer {
    private var pending = Data()
    public init() {}
    public mutating func append(_ bytes: Data) -> [Data] {
        pending.append(bytes)
        var result: [Data] = []
        while pending.count >= RealtimeProtocol.frameBytes {
            result.append(Data(pending.prefix(RealtimeProtocol.frameBytes)))
            pending.removeFirst(RealtimeProtocol.frameBytes)
        }
        return result
    }
    public mutating func finish() -> Data? {
        guard !pending.isEmpty else { return nil }
        pending.append(Data(repeating: 0, count: RealtimeProtocol.frameBytes - pending.count))
        defer { pending = Data() }
        return pending
    }
}
