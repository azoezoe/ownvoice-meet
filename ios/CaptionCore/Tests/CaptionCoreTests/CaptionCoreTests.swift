import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CaptionCore

final class CaptionCoreTests: XCTestCase {
    private var silence: Data { Data(repeating: 0, count: RealtimeProtocol.frameBytes) }
    private var voice: Data { Data((0..<2400).flatMap { _ in [UInt8(0), UInt8(32)] }) }

    func testFiveLanguagesAndSourceReuse() {
        XCTAssertEqual(CaptionLanguage.normalize(["ko", "de", "xx", "ko"]), [.de, .ko])
        XCTAssertEqual(CaptionLanguage.targets([.de, .en, .zh], source: "de"), [.en, .zh])
        XCTAssertEqual(CaptionLanguage.targets([.ko], source: "ko"), [])
        XCTAssertEqual(CaptionLanguage.targets([.zh], source: "zh"), [.zh])
        XCTAssertEqual(CaptionLanguage.targets(CaptionLanguage.defaults, source: ""), CaptionLanguage.defaults)
    }
    func testSettingsNormalizeAndNeverContainCredential() throws {
        var value = MobileSettings(); value.languages = []; value.fontSize = 100; value.spokenLanguage = "invalid"
        value.normalize()
        XCTAssertEqual(value.languages, CaptionLanguage.defaults)
        XCTAssertEqual(value.fontSize, 36); XCTAssertEqual(value.spokenLanguage, "")
        let encoded = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(MobileSettings.self, from: encoded), value)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).lowercased().contains("key"))
    }
    func testSilenceDoesNotCommitOrSendAndPrerollIsBounded() {
        var gate = AudioGate()
        for _ in 0..<100 { XCTAssertEqual(gate.push(silence), []) }
        XCTAssertEqual(gate.finish(), [])
        let start = gate.push(voice)
        XCTAssertEqual(start.count, 4)
        XCTAssertEqual(start.last, .append(voice))
        XCTAssertEqual(gate.finish(), [.clear], "short noises are discarded")
    }
    func testSpeechEndsOnPauseAndStopFlushesLastUtterance() {
        var gate = AudioGate()
        for _ in 0..<3 { _ = gate.push(voice) }
        for _ in 0..<6 { XCTAssertEqual(gate.push(silence), [.append(silence)]) }
        XCTAssertEqual(gate.push(silence), [.append(silence), .commit])
        XCTAssertEqual(gate.finish(), [])
        for _ in 0..<3 { _ = gate.push(voice) }
        XCTAssertEqual(gate.finish(), [.commit])
    }
    func testContinuousLectureIsCommittedEverySixSeconds() {
        var gate = AudioGate()
        for _ in 0..<59 { XCTAssertFalse(gate.push(voice).contains(.commit)) }
        XCTAssertEqual(gate.push(voice), [.append(voice), .commit])
        XCTAssertFalse(gate.push(voice).contains(.commit))
        XCTAssertEqual(AudioGate.rms(silence), 0)
        XCTAssertEqual(AudioGate.rms(voice), 0.25, accuracy: 0.00001)
    }
    func testIrregularAudioBuffersKeepEveryByteAndPadOnlyFinalFrame() {
        var frames = PCMFrameBuffer()
        let input = Data((0..<12002).map { UInt8($0 % 251) })
        var output = frames.append(Data(input.prefix(333)))
        output += frames.append(Data(input.dropFirst(333)))
        XCTAssertEqual(output.count, 2)
        output.append(frames.finish()!)
        let joined = output.reduce(into: Data()) { $0.append($1) }
        XCTAssertEqual(Data(joined.prefix(input.count)), input)
        XCTAssertTrue(joined.dropFirst(input.count).allSatisfy { $0 == 0 })
        XCTAssertNil(frames.finish())
    }
    func testRealtimeUsesManualTurnsAndOptionalLanguageHint() throws {
        for spoken in ["", "de", "ko"] {
            let json = RealtimeProtocol.sessionUpdate(spoken: spoken)
            let session = json["session"] as! [String: Any]
            let audio = session["audio"] as! [String: Any]
            let input = audio["input"] as! [String: Any]
            XCTAssertTrue(input["turn_detection"] is NSNull)
            XCTAssertEqual((input["format"] as! [String: Any])["rate"] as? Int, 24_000)
            let transcription = input["transcription"] as! [String: Any]
            XCTAssertEqual(transcription["model"] as? String, "gpt-live-transcribe")
            XCTAssertEqual(transcription["languages"] as? [String], spoken.isEmpty ? nil : [spoken])
            XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: json))
        }
    }
    func testOutOfOrderCompletionsKeepIdentityAndDoNotRegressFinalText() {
        var buffer = CaptionBuffer(limit: 2)
        buffer.apply(.committed("a")); buffer.apply(.committed("b"))
        buffer.apply(.delta("a", "Guten ")); buffer.apply(.delta("a", "Tag"))
        buffer.apply(.completed("b", "안녕하세요")); buffer.apply(.completed("a", "Guten Tag."))
        buffer.apply(.delta("a", "late"))
        XCTAssertEqual(buffer.captions.map(\.id), ["a", "b"])
        XCTAssertEqual(buffer.captions.map(\.source), ["Guten Tag.", "안녕하세요"])
        buffer.apply(.committed("c"))
        XCTAssertEqual(buffer.captions.map(\.id), ["b", "c"])
    }
    func testProtocolParsesActualEventShapesAndIgnoresMissingIDs() throws {
        XCTAssertEqual(try RealtimeProtocol.parse(Data(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"k","delta":"한국어"}"#.utf8)), .delta("k", "한국어"))
        XCTAssertEqual(try RealtimeProtocol.parse(Data(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"d","transcript":"Danke."}"#.utf8)), .completed("d", "Danke."))
        XCTAssertEqual(try RealtimeProtocol.parse(Data(#"{"type":"conversation.item.input_audio_transcription.completed","transcript":"x"}"#.utf8)), .ignored)
        XCTAssertEqual(try RealtimeProtocol.parse(Data(#"{"type":"error","error":{"message":"test error"}}"#.utf8)), .failure("test error"))
    }
    func testTranslationRequestHasExactSelectedLanguagesAndNoKeyInBody() throws {
        let request = try TranslationClient.request(text: "Hallo!", languages: [.en, .zh, .ko], context: [], key: "test-only-placeholder")
        XCTAssertEqual(request.url?.host, "api.openai.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-only-placeholder")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let format = body["response_format"] as! [String: Any]
        let json = format["json_schema"] as! [String: Any]
        let schema = json["schema"] as! [String: Any]
        XCTAssertEqual(schema["required"] as? [String], ["en", "zh", "ko"])
        XCTAssertFalse(String(decoding: request.httpBody!, as: UTF8.self).contains("test-only-placeholder"))
        XCTAssertEqual(Set((schema["properties"] as! [String: Any]).keys), Set(["en", "zh", "ko"]))
    }
    func testHTTPTranslationValidatesMissingLanguagesAndHandlesRejection() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [StubProtocol.self]
        let client = TranslationClient(session: URLSession(configuration: config))
        StubProtocol.reply = (200, #"{"choices":[{"message":{"content":"{\"zh\":\"你好\",\"ko\":\"안녕하세요\"}"}}]}"#)
        let output = try await client.translate(text: "Hello", selected: [.en, .zh, .ko], spoken: "en", context: [], key: "test")
        XCTAssertEqual(output, ["en": "Hello", "zh": "你好", "ko": "안녕하세요"])
        StubProtocol.reply = (200, #"{"choices":[{"message":{"content":"{\"zh\":\"你好\"}"}}]}"#)
        do {
            _ = try await client.translate(text: "Hello", selected: [.de], spoken: "en", context: [], key: "test")
            XCTFail("missing German must fail")
        } catch { XCTAssertTrue(error.localizedDescription.contains("缺少")) }
        StubProtocol.reply = (401, "{}")
        do {
            _ = try await client.translate(text: "Hello", selected: [.zh], spoken: "en", context: [], key: "test")
            XCTFail("401 must fail")
        } catch { XCTAssertTrue(error.localizedDescription.contains("key")) }
    }
    func testKnownSourceIsShownWithoutMislabellingUnknownSpeech() {
        var caption = Caption(id: "1", source: "안녕하세요")
        XCTAssertEqual(caption.text(for: .ko, spoken: "ko"), "안녕하세요")
        XCTAssertNil(caption.text(for: .en, spoken: ""))
        caption.translations = ["de": "Guten Tag"]
        XCTAssertEqual(caption.text(for: .de, spoken: "ko"), "Guten Tag")
    }
}

private final class StubProtocol: URLProtocol {
    static var reply = (200, "{}")
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, body) = Self.reply
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
